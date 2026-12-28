import express, { Router, type NextFunction, type Request, type Response } from "express";
import { createHash, randomUUID } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { z, type ZodSchema } from "zod";
import { AuthService } from "../auth/auth.service.js";
import { env } from "../config/env.js";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";
import type { BadmintonNewsItem, BadmintonNewsProviding } from "../news/badminton-news.service.js";
import { AliyunOSS } from "../storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "../storage/local-video.storage.js";
import { VideoCoverService } from "../video/video-cover.service.js";
import { CommunityHotFeedService } from "../community/community-hot-feed.service.js";
import { formatSSE, makeEvent, MediaEventBus } from "../media/media-events.js";

type AsyncRoute = (req: Request, res: Response) => Promise<void>;

const accountNumberSchema = z.string().trim().regex(/^\d{8}$/, "账号必须是 8 位数字。");
const credentialsSchema = z.object({
  accountNumber: accountNumberSchema,
  password: z.string().min(8, "密码至少需要 8 位。").max(128)
});
const registerSchema = credentialsSchema.extend({
  nickname: z.string().trim().min(1, "请输入昵称。").max(40)
});
const profileUpdateSchema = z.object({
  username: z.string().trim().min(3).max(32).regex(/^[a-z0-9_]+$/i, "用户名只能包含字母、数字和下划线。").optional(),
  displayName: z.string().trim().min(1).max(40).optional(),
  avatarPath: z.string().trim().max(400).nullable().optional(),
  bio: z.string().trim().max(200).optional()
});
const devicePairSchema = z.object({
  deviceId: z.string().trim().min(1).max(160),
  code: z.string().trim().regex(/^\d{6}$/, "请输入设备显示的 6 位一次性配对码。"),
  nickname: z.string().trim().max(40).optional()
});
const deviceRenameSchema = z.object({ nickname: z.string().trim().min(1).max(40) });
const sportProfileSchema = z.object({
  primarySport: z.string().trim().min(1).max(40).optional(),
  preferredHand: z.string().trim().max(20).nullable().optional(),
  skillLevel: z.string().trim().max(40).nullable().optional(),
  homeCity: z.string().trim().max(80).nullable().optional(),
  trainingGoal: z.string().trim().max(160).nullable().optional()
});
const privacyPreferencesSchema = z.object({
  defaultRecordingVisibility: z.enum(["private", "unlisted", "public"]),
  autoCloudUpload: z.boolean(),
  allowAnalysis: z.boolean(),
  allowCommunityReuse: z.boolean(),
  locationSharing: z.boolean(),
  analyticsConsent: z.boolean()
});
const sportsRangeSchema = z.enum(["7d", "30d", "90d", "all"]);
const dataExportSchema = z.object({
  scopes: z.array(z.enum(["profile", "sessions_metadata", "posts", "analytics_metadata"]))
    .min(1).max(4)
});
const accountDeletionSchema = z.object({ confirm: z.literal(true) });
const postSchema = z.object({
  title: z.string().trim().min(1, "请输入标题。").max(120),
  content: z.string().trim().min(1, "请输入正文。").max(2_000),
  category: z.string().trim().min(1).max(40),
  videoId: z.string().uuid().optional(),
  mediaVariant: z.literal("community_playback").optional(),
  sourceAssetId: z.string().uuid().optional(),
  sourceSessionId: z.string().uuid().optional(),
  sourceHighlightId: z.string().uuid().optional(),
  media: z.array(z.object({
    mediaAssetId: z.string().uuid(),
    sortOrder: z.number().int().min(0).max(5),
    aspectRatio: z.number().min(0.35).max(3)
  })).max(6).default([]),
  visibility: z.enum(["private", "unlisted", "public"]).default("public"),
  location: z.string().trim().max(120).optional(),
  topics: z.array(z.string().trim().min(1).max(40)).max(10).default([])
});
const commentSchema = z.object({
  content: z.string().trim().min(1, "请输入评论内容。").max(500)
});
const feedQuerySchema = z.object({
  cursor: z.string().trim().max(400).optional(),
  offset: z.coerce.number().int().min(0).default(0),
  limit: z.coerce.number().int().min(1).max(24).default(14)
});
const nearbyFeedQuerySchema = feedQuerySchema.extend({
  city: z.string().trim().max(80).optional()
});
const communitySearchSchema = z.object({ query: z.string().trim().min(1).max(80) });
const communityEventSchema = z.object({
  eventId: z.string().uuid(),
  postId: z.string().uuid().optional(),
  type: z.enum(["postImpression", "postOpen", "videoStart", "videoComplete", "like", "collect", "follow", "share"]),
  timestamp: z.string().datetime(),
  context: z.record(z.union([z.string(), z.number(), z.boolean(), z.null()])).optional()
});
const communityEventBatchSchema = z.object({ events: z.array(communityEventSchema).min(1).max(50) });
const reportSchema = z.object({
  reason: z.enum(["spam", "harassment", "unsafe", "copyright", "other"]),
  detail: z.string().trim().max(500).default("")
});
export function createProductRouter(
  database: KwilsDatabase,
  authService: AuthService,
  videoStorage: LocalVideoStorage,
  videoCoverService: VideoCoverService,
  uploadMaxBytes: number,
  newsService: BadmintonNewsProviding,
  oss: AliyunOSS,
  communityHotFeedService: CommunityHotFeedService,
  eventBus: MediaEventBus
): Router {
  const router = Router();
  const authenticated = requireAuth(authService);

  // 资讯封面代理:仅允许这些来源(防 SSRF),命中内存缓存秒回,否则服务器回源(国内可达)。
  const newsImageHosts = new Set([
    "i0.wp.com", "i1.wp.com", "i2.wp.com",
    "badmintonasia.org", "www.badmintonasia.org"
  ]);
  const newsImageCache = new Map<string, { type: string; body: Buffer; expiresAt: number }>();
  const NEWS_IMAGE_TTL_MS = 24 * 60 * 60 * 1000;
  const NEWS_IMAGE_MAX_ENTRIES = 96;
  const NEWS_IMAGE_MAX_BYTES = 6 * 1024 * 1024;

  router.post("/auth/register", asyncRoute(async (req, res) => {
    const input = parseRequest(registerSchema, req.body);
    if (database.findUserByAccountNumber(input.accountNumber)) {
      throw new AppError(409, "ACCOUNT_ALREADY_REGISTERED", "这个账号已经注册，请直接登录或更换账号。");
    }
    const user = database.createUser({
      id: authService.makeUserId(),
      accountNumber: input.accountNumber,
      passwordHash: await authService.hashPassword(input.password),
      nickname: input.nickname
    });
    sendSuccess(res, {
      token: authService.issueToken(user),
      profile: database.profile(user.id),
      subscription: database.subscription(user.id)
    }, 201);
  }));

  router.post("/auth/login", asyncRoute(async (req, res) => {
    const input = parseRequest(credentialsSchema, req.body);
    const user = database.findUserByAccountNumber(input.accountNumber);
    if (!user || !await authService.verifyPassword(input.password, user.password_hash)) {
      throw new AppError(401, "INVALID_CREDENTIALS", "账号或密码不正确。");
    }
    if (user.status === "banned") {
      throw new AppError(403, "USER_BANNED", "该账号已被封禁，请联系 Kwils 客服。");
    }
    sendSuccess(res, {
      token: authService.issueToken(user),
      profile: database.profile(user.id),
      subscription: database.subscription(user.id)
    });
  }));

  router.get("/auth/session", authenticated, route((req, res) => {
    sendSuccess(res, {
      profile: database.profile(req.auth.id),
      subscription: database.subscription(req.auth.id)
    });
  }));

  router.get("/user/profile", authenticated, route((req, res) => {
    sendSuccess(res, database.profile(req.auth.id));
  }));

  router.put("/user/profile", authenticated, express.json(), route((req, res) => {
    const input = parseRequest(profileUpdateSchema, req.body);
    const updated = database.updateProfile(req.auth.id, input);
    if (!updated) {
      throw new AppError(404, "USER_NOT_FOUND", "用户资料不存在。");
    }
    sendSuccess(res, updated);
  }));

  router.delete("/user/account", authenticated, route((_req, _res) => {
    throw new AppError(409, "ACCOUNT_DELETION_CONFIRMATION_REQUIRED", "请通过正式账号删除流程确认并等待数据清理。");
  }));

  router.post("/user/account/deletion", authenticated, asyncRoute(async (req, res) => {
    parseRequest(accountDeletionSchema, req.body);
    const job = database.beginAccountDeletion((req as AuthenticatedRequest).auth.id);
    for (const video of job.files.videos) {
      try { fs.rmSync(videoStorage.uploadedPath(video.storageFilename), { force: true }); } catch { /* cleanup continues */ }
      if (video.coverFilename) {
        try { fs.rmSync(videoStorage.coverPath(video.coverFilename), { force: true }); } catch { /* cleanup continues */ }
      }
      if (oss.configured) {
        await oss.remove(oss.key("uploads", video.storageFilename));
        if (video.coverFilename) await oss.remove(oss.key("video-covers", video.coverFilename));
      }
    }
    for (const image of job.files.images) {
      try { fs.rmSync(videoStorage.imagePath(image), { force: true }); } catch { /* cleanup continues */ }
      if (oss.configured) await oss.remove(oss.key("images", image));
    }
    for (const filename of job.files.aiExports) {
      try { fs.rmSync(videoStorage.aiExportPath(filename), { force: true }); } catch { /* cleanup continues */ }
      if (oss.configured) await oss.remove(oss.key("ai-exports", filename));
    }
    database.completeAccountDeletion(job.id, (req as AuthenticatedRequest).auth.id);
    sendSuccess(res, { id: job.id, state: "completed" });
  }));

  router.get("/devices", authenticated, route((req, res) => {
    sendSuccess(res, database.listDeviceBindings(req.auth.id));
  }));

  router.post("/devices/pair", authenticated, route((req, res) => {
    const input = parseRequest(devicePairSchema, req.body);
    const result = database.pairDevice({ userId: req.auth.id, ...input });
    if (result.status !== "paired") {
      if (result.status === "device_not_found") throw new AppError(404, "DEVICE_NOT_FOUND", "后台尚未登记这个设备。");
      if (result.status === "challenge_missing") throw new AppError(409, "PAIRING_CHALLENGE_MISSING", "设备没有可用的一次性配对挑战，请在设备端重新生成。");
      if (result.status === "challenge_expired") throw new AppError(410, "PAIRING_CODE_EXPIRED", "配对码已过期，请在设备端重新生成。");
      throw new AppError(401, "PAIRING_CODE_INVALID", "配对码不正确。");
    }
    sendSuccess(res, result.binding, 201);
  }));

  router.get("/devices/:id", authenticated, route((req, res) => {
    const binding = database.deviceBinding(req.auth.id, routeID(req));
    if (!binding) throw new AppError(404, "DEVICE_BINDING_NOT_FOUND", "设备绑定不存在或不属于当前账号。");
    sendSuccess(res, binding);
  }));

  router.get("/devices/:id/diagnostics", authenticated, route((req, res) => {
    const report = database.deviceDiagnosticReport(req.auth.id, routeID(req));
    if (!report) throw new AppError(404, "DEVICE_BINDING_NOT_FOUND", "设备绑定不存在或不属于当前账号。");
    sendSuccess(res, report);
  }));

  router.put("/devices/:id", authenticated, route((req, res) => {
    const binding = database.renameDeviceBinding(req.auth.id, routeID(req), parseRequest(deviceRenameSchema, req.body).nickname);
    if (!binding) throw new AppError(404, "DEVICE_BINDING_NOT_FOUND", "设备绑定不存在或已撤销。");
    sendSuccess(res, binding);
  }));

  router.delete("/devices/:id", authenticated, route((req, res) => {
    const binding = database.revokeDeviceBinding(req.auth.id, routeID(req));
    if (!binding) throw new AppError(404, "DEVICE_BINDING_NOT_FOUND", "设备绑定不存在或已撤销。");
    sendSuccess(res, binding);
  }));

  router.get("/user/sport-profile", authenticated, route((req, res) => {
    sendSuccess(res, database.sportProfile(req.auth.id));
  }));

  router.put("/user/sport-profile", authenticated, route((req, res) => {
    sendSuccess(res, database.updateSportProfile(req.auth.id, parseRequest(sportProfileSchema, req.body)));
  }));

  router.get("/user/sports-summary", authenticated, route((req, res) => {
    const range = sportsRangeSchema.safeParse(req.query.range ?? "30d");
    if (!range.success) throw new AppError(400, "INVALID_RANGE", "时间范围仅支持 7d、30d、90d 或 all。");
    sendSuccess(res, database.sportsSummary(req.auth.id, range.data));
  }));

  router.get("/user/privacy-preferences", authenticated, route((req, res) => {
    sendSuccess(res, database.privacyPreferences(req.auth.id));
  }));

  router.put("/user/privacy-preferences", authenticated, route((req, res) => {
    sendSuccess(res, database.updatePrivacyPreferences(req.auth.id, parseRequest(privacyPreferencesSchema, req.body)));
  }));

  router.post("/user/data-exports", authenticated, route((req, res) => {
    const input = parseRequest(dataExportSchema, req.body);
    sendSuccess(res, database.createDataExportJob(req.auth.id, input.scopes), 202);
  }));

  router.get("/user/data-exports/:id", authenticated, route((req, res) => {
    const job = database.dataExportJob(req.auth.id, routeID(req));
    if (!job) throw new AppError(404, "DATA_EXPORT_NOT_FOUND", "数据导出任务不存在。");
    sendSuccess(res, job);
  }));

  router.get("/subscriptions/me", authenticated, route((req, res) => {
    sendSuccess(res, database.subscription(req.auth.id));
  }));

  router.get("/videos", authenticated, route((req, res) => {
    sendSuccess(res, database.listVideos(req.auth.id));
  }));

  router.post(
    "/videos/upload",
    authenticated,
    express.raw({ type: ["video/quicktime", "video/mp4", "application/octet-stream"], limit: uploadMaxBytes }),
    asyncRoute(async (req, res) => {
      const authenticatedRequest = req as AuthenticatedRequest;
      if (!Buffer.isBuffer(req.body)) {
        throw new AppError(415, "UNSUPPORTED_VIDEO_TYPE", "请上传 MOV 或 MP4 视频文件。");
      }
      // 云空间配额校验(视频 + 图片共同计入)
      const usedBytes = database.storageUsage(authenticatedRequest.auth.id).totalBytes;
      const quotaBytes = database.storageQuotaBytesForUser(authenticatedRequest.auth.id);
      if (usedBytes + req.body.length > quotaBytes) {
        throw new AppError(413, "STORAGE_QUOTA_EXCEEDED",
          `云空间不足:已用 ${(usedBytes / 1048576).toFixed(0)}MB / ${(quotaBytes / 1073741824).toFixed(0)}GB,无法再上传该视频。请先在云空间删除部分文件。`);
      }
      const stored = videoStorage.save(req.body, req.header("content-type") || "application/octet-stream");
      const durationSeconds = Number.parseFloat(req.header("x-video-duration") || "0");
      const video = database.createVideo({
        userId: authenticatedRequest.auth.id,
        title: decodeHeader(req.header("x-video-title")) || "Kwils 本地录像",
        courtName: decodeHeader(req.header("x-court-name")) || "未命名球场",
        durationSeconds: Number.isFinite(durationSeconds) ? Math.max(0, durationSeconds) : 0,
        storageFilename: stored.filename,
        mimeType: stored.mimeType,
        sizeBytes: stored.sizeBytes
      });
      database.enqueueMediaPipeline({ userId: (req as AuthenticatedRequest).auth.id, videoId: video.id });
      const selectedCover = copySelectedHighlightCover(
        database,
        videoStorage,
        req.header("x-highlight-clip-id"),
        authenticatedRequest.auth.id
      );
      const cover = selectedCover ?? await videoCoverService.generate(stored.filename);
      if (cover) {
        database.createVideoCover({ videoId: video.id, storageFilename: cover.filename, mimeType: cover.mimeType });
      }
      // Mirror the durable copies to Aliyun OSS (no-op when OSS is not configured).
      if (oss.configured) {
        await oss.putFile(oss.key("uploads", stored.filename), videoStorage.uploadedPath(stored.filename), stored.mimeType);
        if (cover) {
          await oss.putFile(oss.key("video-covers", cover.filename), videoStorage.coverPath(cover.filename), cover.mimeType);
        }
      }
      sendSuccess(res, {
        ...video,
        hasCover: Boolean(cover),
        coverPath: cover ? `/videos/${video.id}/cover` : null
      }, 201);
    })
  );

  router.get("/videos/:id/cover", (req, res, next) => {
    try {
      const cover = database.videoCoverFile(routeID(req));
      if (!cover) {
        throw new AppError(404, "VIDEO_COVER_NOT_FOUND", "这个录像暂时没有可用封面。");
      }
      if (oss.configured) {
        res.redirect(oss.url(oss.key("video-covers", cover.storage_filename)));
        return;
      }
      const filePath = videoStorage.coverPath(cover.storage_filename);
      if (!fs.existsSync(filePath)) {
        throw new AppError(404, "VIDEO_COVER_NOT_FOUND", "这个录像封面文件不存在。");
      }
      res.type(cover.mime_type).sendFile(filePath);
    } catch (error) {
      next(error);
    }
  });

  // Stream the original video file (owner-only). Lets the app play cloud videos.
  router.get("/videos/:id/file", authenticated, (req, res, next) => {
    try {
      const authReq = req as AuthenticatedRequest;
      const file = database.videoFile(routeID(req));
      if (!file || file.user_id !== authReq.auth.id) {
        throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这个视频。");
      }
      if (oss.configured) {
        res.redirect(oss.url(oss.key("uploads", file.storage_filename)));
        return;
      }
      const filePath = videoStorage.uploadedPath(file.storage_filename);
      if (!fs.existsSync(filePath)) {
        throw new AppError(404, "VIDEO_FILE_NOT_FOUND", "视频文件不存在。");
      }
      res.type(file.mime_type).sendFile(filePath);
    } catch (error) {
      next(error);
    }
  });

  // Stream only the optimized proxy rendition. Original uploads remain owner-only.
  router.get("/videos/:id/file/public", (req, res, next) => {
    try {
      const videoId = routeID(req);
      if (!database.videoIsPublic(videoId)) {
        throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这个社区视频。");
      }
      const proxyPath = database.communityRenditionFiles(videoId).proxyPath;
      if (!proxyPath) {
        throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这个社区视频。");
      }
      if (oss.configured) {
        res.redirect(oss.url(oss.key("community-renditions", `${videoId}/${proxyPath}`)));
        return;
      }
      const filePath = videoStorage.renditionPath(videoId, proxyPath);
      if (!fs.existsSync(filePath)) {
        throw new AppError(404, "VIDEO_FILE_NOT_FOUND", "社区视频文件不存在。");
      }
      res.set("Cache-Control", "public, max-age=31536000, immutable");
      res.type("video/mp4").sendFile(filePath);
    } catch (error) {
      next(error);
    }
  });

  router.get("/videos/:id/hls/*path", (req, res, next) => {
    try {
      const videoId = routeID(req);
      const wildcard = req.params.path;
      const requestedPath = Array.isArray(wildcard) ? wildcard.join("/") : wildcard;
      if (!requestedPath || !database.videoIsPublic(videoId)) {
        throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这个社区视频。");
      }
      const hlsManifestPath = database.communityRenditionFiles(videoId).hlsManifestPath;
      if (!hlsManifestPath) {
        throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这个社区视频。");
      }
      if (oss.configured) {
        res.redirect(oss.url(oss.key("community-renditions", `${videoId}/${requestedPath}`)));
        return;
      }
      const filePath = videoStorage.renditionPath(videoId, requestedPath);
      if (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
        throw new AppError(404, "VIDEO_FILE_NOT_FOUND", "社区播放文件不存在。");
      }
      res.set("Cache-Control", "public, max-age=31536000, immutable");
      res.type(hlsContentType(requestedPath)).sendFile(filePath);
    } catch (error) {
      next(error);
    }
  });

  // Delete a cloud video (owner-only): DB rows + local files (+ OSS).
  router.delete("/videos/:id", authenticated, (req, res, next) => {
    try {
      const authReq = req as AuthenticatedRequest;
      const impact = database.mediaDeletionImpact(routeID(req), authReq.auth.id);
      if (impact && Number(impact.postCount) > 0) {
        throw new AppError(409, "MEDIA_HAS_POST_DEPENDENCIES", "录像已被动态使用，请通过媒体删除确认流程处理依赖。");
      }
      const removed = database.deleteVideo(routeID(req), authReq.auth.id);
      if (!removed) {
        throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这个视频，或无权删除。");
      }
      try { fs.rmSync(videoStorage.uploadedPath(removed.storageFilename), { force: true }); } catch { /* ignore */ }
      if (removed.coverFilename) {
        try { fs.rmSync(videoStorage.coverPath(removed.coverFilename), { force: true }); } catch { /* ignore */ }
      }
      for (const filename of removed.aiExportFilenames) {
        try { fs.rmSync(videoStorage.aiExportPath(filename), { force: true }); } catch { /* ignore */ }
      }
      if (oss.configured) {
        void oss.remove(oss.key("uploads", removed.storageFilename));
        if (removed.coverFilename) { void oss.remove(oss.key("video-covers", removed.coverFilename)); }
        for (const filename of removed.aiExportFilenames) { void oss.remove(oss.key("ai-exports", filename)); }
      }
      sendSuccess(res, { deleted: true });
    } catch (error) {
      next(error);
    }
  });

  router.get("/media/:id/deletion-impact", authenticated, route((req, res) => {
    const impact = database.mediaDeletionImpact(routeID(req), req.auth.id);
    if (!impact) throw new AppError(404, "MEDIA_NOT_FOUND", "找不到这条录像，或无权访问。");
    sendSuccess(res, impact);
  }));

  router.delete("/media/:id", authenticated, asyncRoute(async (req, res) => {
    const id = routeID(req);
    const impact = database.mediaDeletionImpact(id, (req as AuthenticatedRequest).auth.id);
    if (!impact) throw new AppError(404, "MEDIA_NOT_FOUND", "找不到这条录像，或无权访问。");
    if (Number(impact.postCount) > 0 && req.query.deletePosts !== "true") {
      throw new AppError(409, "MEDIA_HAS_POST_DEPENDENCIES", "录像已被动态使用，确认后将同时删除相关动态；取消不会改变录像。");
    }
    if (req.query.deletePosts === "true") {
      database.deletePostsForVideo(id, (req as AuthenticatedRequest).auth.id);
    }
    const removed = database.deleteVideo(id, (req as AuthenticatedRequest).auth.id);
    if (!removed) throw new AppError(404, "MEDIA_NOT_FOUND", "录像删除失败或已不存在。");
    try { fs.rmSync(videoStorage.uploadedPath(removed.storageFilename), { force: true }); } catch { /* cleanup continues */ }
    if (removed.coverFilename) {
      try { fs.rmSync(videoStorage.coverPath(removed.coverFilename), { force: true }); } catch { /* cleanup continues */ }
    }
    for (const filename of removed.aiExportFilenames) {
      try { fs.rmSync(videoStorage.aiExportPath(filename), { force: true }); } catch { /* cleanup continues */ }
    }
    if (oss.configured) {
      await oss.remove(oss.key("uploads", removed.storageFilename));
      if (removed.coverFilename) await oss.remove(oss.key("video-covers", removed.coverFilename));
      for (const filename of removed.aiExportFilenames) await oss.remove(oss.key("ai-exports", filename));
    }
    sendSuccess(res, { deleted: true, deletedPostCount: Number(impact.postCount) });
  }));

  router.get("/community/feed", authenticated, asyncRoute(async (req, res) => {
    const authReq = req as AuthenticatedRequest;
    const { cursor, offset = 0, limit = 14 } = parseRequest(feedQuerySchema, req.query);
    const userPosts = database.feed(authReq.auth.id);
    let news: BadmintonNewsItem[] = [];
    try {
      news = await newsService.list();
    } catch {
      // 用户动态仍应可用；资讯服务恢复后会在下一次刷新自动回到信息流。
    }
    const organized = await communityHotFeedService.organize([
      ...userPosts,
      ...news.map(newsCommunityPost)
    ], { viewerScope: authReq.auth.id }, feedRankingVersion(database));
    const page = rankedPage(organized, cursor, offset, limit);
    sendSuccess(res, {
      items: page.items,
      nextCursor: page.nextCursor,
      hasMore: page.nextCursor !== null
    });
  }));

  router.get("/community/following/feed", authenticated, asyncRoute(async (req, res) => {
    const authReq = req as AuthenticatedRequest;
    const { cursor, offset = 0, limit = 14 } = parseRequest(feedQuerySchema, req.query);
    const feed = await communityHotFeedService.organize(
      database.followingFeed(authReq.auth.id),
      { viewerScope: authReq.auth.id },
      feedRankingVersion(database)
    );
    const page = rankedPage(feed, cursor, offset, limit);
    sendSuccess(res, {
      items: page.items,
      nextCursor: page.nextCursor,
      hasMore: page.nextCursor !== null
    });
  }));

  router.get("/community/nearby/feed", authenticated, asyncRoute(async (req, res) => {
    const authReq = req as AuthenticatedRequest;
    const { cursor, offset = 0, limit = 14, city } = parseRequest(nearbyFeedQuerySchema, req.query);
    const feed = await communityHotFeedService.organize(
      database.nearbyFeed(authReq.auth.id, city),
      { homeCity: city, viewerScope: authReq.auth.id },
      feedRankingVersion(database)
    );
    const page = rankedPage(feed, cursor, offset, limit);
    sendSuccess(res, {
      items: page.items,
      nextCursor: page.nextCursor,
      hasMore: page.nextCursor !== null
    });
  }));

  router.get("/community/latest/feed", authenticated, asyncRoute(async (req, res) => {
    const authReq = req as AuthenticatedRequest;
    const { cursor, offset = 0, limit = 14 } = parseRequest(feedQuerySchema, req.query);
    let news: BadmintonNewsItem[] = [];
    try {
      news = await newsService.list();
    } catch {
      // 用户动态仍应可用；资讯服务恢复后会在下一次刷新自动回到信息流。
    }
    const feed = [...database.feed(authReq.auth.id), ...news.map(newsCommunityPost)]
      .sort((left, right) => right.createdAt.localeCompare(left.createdAt) || left.id.localeCompare(right.id));
    const page = rankedPage(feed, cursor, offset, limit);
    sendSuccess(res, {
      items: page.items,
      nextCursor: page.nextCursor,
      hasMore: page.nextCursor !== null
    });
  }));

  router.get("/community/search", authenticated, route((req, res) => {
    const { query } = parseRequest(communitySearchSchema, req.query);
    sendSuccess(res, database.searchCommunity(req.auth.id, query));
  }));

  router.get("/community/topics", authenticated, route((_req, res) => {
    sendSuccess(res, database.listTopics());
  }));

  router.get("/community/realtime", authenticated, (req, res) => {
    const userId = (req as AuthenticatedRequest).auth.id;
    res.status(200).set({
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-transform",
      Connection: "keep-alive",
      "X-Accel-Buffering": "no"
    });
    res.write("retry: 3000\n\n");
    res.write(formatSSE(makeEvent("heartbeat", { hello: true })));
    const unsubscribe = eventBus.subscribe(res, (event) => {
      if (event.type !== "community.post_stats.updated") return false;
      const data = event.data as { visibility?: string; authorId?: string } | undefined;
      return data?.visibility === "public" || data?.authorId === userId;
    });
    const heartbeat = setInterval(() => {
      try { res.write(formatSSE(makeEvent("heartbeat"))); } catch { /* client disconnected */ }
    }, 15_000);
    if (typeof heartbeat.unref === "function") heartbeat.unref();
    req.on("close", () => { clearInterval(heartbeat); unsubscribe(); });
  });

  router.post("/community/events/batch", authenticated, route((req, res) => {
    const preferences = database.privacyPreferences(req.auth.id);
    if (preferences.analyticsConsent !== true) {
      sendSuccess(res, { accepted: 0, duplicates: 0, privacySuppressed: true });
      return;
    }
    const { events } = parseRequest(communityEventBatchSchema, req.body);
    sendSuccess(res, { ...database.recordCommunityEvents(req.auth.id, events), privacySuppressed: false }, 202);
  }));

  router.get("/community/users", authenticated, route((req, res) => {
    sendSuccess(res, database.communityUsers(req.auth.id));
  }));

  router.post("/community/users/:id/follow", authenticated, route((req, res) => {
    if (routeID(req) === req.auth.id) {
      throw new AppError(400, "SELF_FOLLOW_NOT_ALLOWED", "不能关注自己。");
    }
    const user = database.toggleFollow(routeID(req), req.auth.id);
    if (!user) {
      throw new AppError(404, "USER_NOT_FOUND", "这个球友不存在或已注销。");
    }
    sendSuccess(res, user);
  }));

  router.get("/community/news", authenticated, asyncRoute(async (_req, res) => {
    sendSuccess(res, await newsService.list());
  }));

  // 封面图代理(无需登录:App 的 AsyncImage 不带 token)。绕过国内对 i0.wp.com 的封锁。
  router.get("/community/news/image", asyncRoute(async (req, res) => {
    const src = typeof req.query.src === "string" ? req.query.src : "";
    let target: URL;
    try {
      target = new URL(src);
    } catch {
      throw new AppError(400, "BAD_IMAGE_URL", "图片地址无效。");
    }
    if (target.protocol !== "https:" || !newsImageHosts.has(target.hostname)) {
      throw new AppError(400, "IMAGE_HOST_NOT_ALLOWED", "不支持的图片来源。");
    }

    const cached = newsImageCache.get(src);
    if (cached && cached.expiresAt > Date.now()) {
      res.setHeader("Content-Type", cached.type);
      res.setHeader("Cache-Control", "public, max-age=86400, immutable");
      res.end(cached.body);
      return;
    }

    const upstream = await fetch(target, {
      headers: { accept: "image/avif,image/webp,image/*;q=0.8" },
      signal: AbortSignal.timeout(8_000)
    });
    const type = upstream.headers.get("content-type") ?? "image/jpeg";
    if (!upstream.ok || !type.startsWith("image/")) {
      throw new AppError(502, "IMAGE_FETCH_FAILED", "封面暂时加载失败。");
    }
    const body = Buffer.from(await upstream.arrayBuffer());
    if (body.byteLength > NEWS_IMAGE_MAX_BYTES) {
      throw new AppError(413, "IMAGE_TOO_LARGE", "封面文件过大。");
    }

    newsImageCache.set(src, { type, body, expiresAt: Date.now() + NEWS_IMAGE_TTL_MS });
    if (newsImageCache.size > NEWS_IMAGE_MAX_ENTRIES) {
      const oldest = newsImageCache.keys().next().value;
      if (oldest) {
        newsImageCache.delete(oldest);
      }
    }

    res.setHeader("Content-Type", type);
    res.setHeader("Cache-Control", "public, max-age=86400, immutable");
    res.end(body);
  }));

  router.post("/posts", authenticated, route((req, res) => {
    try {
      sendSuccess(res, database.createPost({ userId: req.auth.id, ...parseRequest(postSchema, req.body) }), 201);
    } catch (error) {
      if (error instanceof Error && error.message === "COMMUNITY_PLAYBACK_REQUIRED") {
        throw new AppError(409, "COMMUNITY_PLAYBACK_REQUIRED", "视频帖子必须引用已生成的社区播放版本。");
      }
      if (error instanceof Error && error.message === "COMMUNITY_MEDIA_NOT_READY") {
        throw new AppError(409, "COMMUNITY_MEDIA_NOT_READY", "社区播放版本尚未就绪，帖子未公开。");
      }
      if (error instanceof Error && error.message === "COMMUNITY_IMAGE_NOT_READY") {
        throw new AppError(409, "COMMUNITY_IMAGE_NOT_READY", "图片尚未上传完成或不属于当前账号，帖子未公开。");
      }
      if (error instanceof Error && error.message === "COMMUNITY_IMAGE_MEDIA_INVALID") {
        throw new AppError(400, "COMMUNITY_IMAGE_MEDIA_INVALID", "图片帖子需要 1 至 6 张顺序唯一的图片。");
      }
      throw error;
    }
  }));

  router.get("/posts/:id", authenticated, route((req, res) => {
    const detail = database.postDetail(routeID(req), req.auth.id);
    if (!detail) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或已被移除。");
    }
    sendSuccess(res, detail);
  }));

  router.get("/posts/:id/creator-analytics", authenticated, route((req, res) => {
    const analytics = database.creatorAnalytics(routeID(req), req.auth.id);
    if (!analytics) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或不属于当前账号。");
    }
    sendSuccess(res, analytics);
  }));

  router.delete("/posts/:id", authenticated, asyncRoute(async (req, res) => {
    const authReq = req as AuthenticatedRequest;
    if (!database.deleteOwnedPost(routeID(req), authReq.auth.id)) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或不属于当前账号。");
    }
    const cleanup = database.releaseOrphanedCommunityRendition(routeID(req), authReq.auth.id);
    if (cleanup.renditionReleased && cleanup.videoId) {
      try { fs.rmSync(videoStorage.renditionVideoDirectory(cleanup.videoId), { recursive: true, force: true }); } catch { /* retry later */ }
      await oss.removePrefix(oss.key("community-renditions", `${cleanup.videoId}/`));
    }
    sendSuccess(res, {
      deleted: true,
      originalRecordingPreserved: true,
      renditionReleased: cleanup.renditionReleased,
      activeReferenceCount: cleanup.activeReferenceCount
    });
  }));

  router.post("/posts/:id/report", authenticated, route((req, res) => {
    const input = parseRequest(reportSchema, req.body);
    const report = database.reportPost(req.auth.id, routeID(req), input.reason, input.detail ?? "");
    if (!report) throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或已被移除。");
    sendSuccess(res, report, 201);
  }));

  router.post("/posts/:id/hide", authenticated, route((req, res) => {
    if (!database.hidePost(req.auth.id, routeID(req))) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或已被移除。");
    }
    sendSuccess(res, { hidden: true });
  }));

  router.post("/community/users/:id/block", authenticated, route((req, res) => {
    if (!database.blockUser(req.auth.id, routeID(req))) {
      throw new AppError(400, "USER_BLOCK_NOT_ALLOWED", "无法屏蔽这个账号。");
    }
    sendSuccess(res, { blocked: true, userId: routeID(req) });
  }));

  router.post("/posts/:id/like", authenticated, route((req, res) => {
    const post = database.toggleLike(routeID(req), req.auth.id);
    if (!post) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或已被移除。");
    }
    sendSuccess(res, post);
  }));

  router.post("/posts/:id/favorite", authenticated, route((req, res) => {
    const post = database.toggleFavorite(routeID(req), req.auth.id);
    if (!post) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或已被移除。");
    }
    sendSuccess(res, post);
  }));

  router.post("/posts/:id/comment", authenticated, route((req, res) => {
    const postId = routeID(req);
    if (!database.postDetail(postId, req.auth.id)) {
      throw new AppError(404, "POST_NOT_FOUND", "这条动态不存在或已被移除。");
    }
    const detail = database.addComment(postId, req.auth.id, parseRequest(commentSchema, req.body).content);
    if (!detail) {
      throw new AppError(409, "COMMENT_CREATE_FAILED", "评论未能保存，请重试。");
    }
    eventBus.publish("community.post_stats.updated", {
      postId,
      commentCount: detail.post.comments,
      visibility: detail.post.visibility,
      authorId: detail.post.authorId
    });
    sendSuccess(res, detail, 201);
  }));

  return router;
}

function newsCommunityPost(item: BadmintonNewsItem) {
  return {
    id: stableNewsUUID(item.id),
    videoId: null,
    title: item.localizedTitle || item.title,
    content: item.articleBody || item.localizedSummary || item.summary,
    category: "热点",
    authorId: null,
    author: item.source,
    likes: 0,
    comments: 0,
    favorites: 0,
    liked: false,
    favorited: false,
    createdAt: item.publishedAt,
    badge: item.aiOrganized ? "AI 整理资讯" : "实时赛事资讯",
    sportTag: "羽毛球热点",
    followingAuthor: false,
    hasVideoCover: Boolean(item.imageURL),
    videoCoverPath: item.imageURL ?? null,
    feedReason: "实时体育热点",
    aiSummary: item.localizedSummary || item.summary || null,
    aiTags: ["羽毛球", "热点", item.source],
    aiOrganized: item.aiOrganized,
    isSeedData: false,
    externalStory: true,
    externalSourceURL: item.url,
    sourceName: item.source
  };
}

function stableNewsUUID(id: string): string {
  const hex = createHash("sha256").update(`kwils-news:${id}`).digest("hex").slice(0, 32);
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

function feedRankingVersion(database: KwilsDatabase): "v1" | "v2" {
  const flags = new Set(database.listFeatureFlags(env.featureFlagNamespace));
  return flags.has("feed_ranking_v2") ? "v2" : "v1";
}

function rankedPage<T extends { id: string }>(items: T[], cursor: string | undefined, offset: number, limit: number) {
  let start = offset;
  if (cursor) {
    try {
      const decoded = JSON.parse(Buffer.from(cursor, "base64url").toString("utf8")) as { afterId?: string };
      const index = decoded.afterId ? items.findIndex((item) => item.id === decoded.afterId) : -1;
      start = index >= 0 ? index + 1 : 0;
    } catch {
      start = 0;
    }
  }
  const pageItems = items.slice(start, start + limit);
  const hasMore = start + pageItems.length < items.length;
  const nextCursor = hasMore && pageItems.length > 0
    ? Buffer.from(JSON.stringify({ afterId: pageItems[pageItems.length - 1]!.id }), "utf8").toString("base64url")
    : null;
  return { items: pageItems, nextCursor };
}

function asyncRoute(handler: AsyncRoute) {
  return (req: Request, res: Response, next: NextFunction): void => {
    void handler(req, res).catch(next);
  };
}

function route(handler: (req: AuthenticatedRequest, res: Response) => void) {
  return (req: Request, res: Response, next: NextFunction): void => {
    try {
      handler(req as AuthenticatedRequest, res);
    } catch (error) {
      next(error);
    }
  };
}

function parseRequest<T>(schema: ZodSchema<T>, body: unknown): T {
  const parsed = schema.safeParse(body);
  if (!parsed.success) {
    throw new AppError(400, "INVALID_REQUEST", parsed.error.issues[0]?.message || "请求内容不完整。");
  }
  return parsed.data;
}

function sendSuccess<T>(res: Response, data: T, statusCode = 200): void {
  res.status(statusCode).json({ success: true, data, requestId: res.locals.requestId });
}

function decodeHeader(value: string | undefined): string {
  if (!value) {
    return "";
  }
  try {
    return decodeURIComponent(value);
  } catch {
    return "";
  }
}

function routeID(req: Request): string {
  const id = req.params.id;
  if (typeof id !== "string") {
    throw new AppError(400, "INVALID_REQUEST", "请求参数无效。");
  }
  return id;
}

function hlsContentType(filePath: string): string {
  if (filePath.endsWith(".m3u8")) return "application/vnd.apple.mpegurl";
  if (filePath.endsWith(".ts")) return "video/mp2t";
  if (filePath.endsWith(".m4s")) return "video/iso.segment";
  return "application/octet-stream";
}

function copySelectedHighlightCover(
  database: KwilsDatabase,
  videoStorage: LocalVideoStorage,
  clipId: string | undefined,
  userId: string
): { filename: string; mimeType: string } | undefined {
  const trimmedClipId = clipId?.trim();
  if (!trimmedClipId) {
    return undefined;
  }

  const clip = database.highlightClipFile(trimmedClipId);
  if (!clip || clip.user_id !== userId || clip.status !== "exported" || !clip.cover_filename) {
    return undefined;
  }

  const sourcePath = videoStorage.aiExportPath(clip.cover_filename);
  if (!fs.existsSync(sourcePath)) {
    return undefined;
  }

  const isPNG = path.extname(clip.cover_filename).toLowerCase() === ".png";
  const filename = `${randomUUID()}${isPNG ? ".png" : ".jpg"}`;
  fs.copyFileSync(sourcePath, videoStorage.coverPath(filename));
  return {
    filename,
    mimeType: isPNG ? "image/png" : "image/jpeg"
  };
}
