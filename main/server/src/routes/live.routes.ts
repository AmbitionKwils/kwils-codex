import express, { Router, type Response } from "express";
import fs from "node:fs";
import path from "node:path";
import { z } from "zod";
import { AuthService } from "../auth/auth.service.js";
import { env } from "../config/env.js";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";
import { LocalVideoStorage } from "../storage/local-video.storage.js";
import { VideoCoverService } from "../video/video-cover.service.js";
import { logger } from "../utils/logger.js";

function sendSuccess<T>(res: Response, data: T, statusCode = 200): void {
  res.status(statusCode).json({ success: true, data, requestId: res.locals.requestId });
}

const restreamSchema = z.object({
  platform: z.string().trim().min(1).max(40),
  server: z.string().trim().regex(/^rtmps?:\/\//i, "推流服务器必须以 rtmp:// 开头").max(400),
  streamKey: z.string().trim().min(1).max(800),
  enabled: z.boolean().default(true)
});

/**
 * 直播中继(大疆链路③的 Kwils 版):
 *   App/机位 ──RTMP──▶ SRS(本机) ──forward──▶ 抖音等平台
 *                         └──DVR 录制──▶ on_dvr 回调 ──▶ 云空间(计 2GB 配额)──▶ AI
 * SRS 配置见 deploy/live/srs.conf;回调地址均为本路由的 /live/hooks/*。
 */
export function createLiveRouter(
  database: KwilsDatabase,
  authService: AuthService,
  videoStorage: LocalVideoStorage,
  videoCoverService: VideoCoverService
): Router {
  const router = Router();
  const authenticated = requireAuth(authService);
  // SRS 的 DVR 输出目录(容器内 /dvr 挂载到这里)
  const dvrRoot = path.join(env.dataDir, "live-dvr");
  fs.mkdirSync(dvrRoot, { recursive: true });

  // ───────── 用户接口 ─────────

  /** 取本人专属推流地址(地址即凭证,泄露可重置——后续可加 reset 接口)。 */
  router.get("/live/ingest", authenticated, (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      const key = database.ensureLiveStreamKey(userId);
      sendSuccess(res, {
        server: `rtmp://${env.publicRtmpHost}/live`,
        streamKey: key,
        url: `rtmp://${env.publicRtmpHost}/live/${key}`,
        note: "推到该地址后:服务器自动转推已启用的平台,并把整场录像存入你的云空间"
      });
    } catch (error) { next(error); }
  });

  /** 配置/更新一个转推目标(如抖音的推流地址+密钥;服务器代为转推)。 */
  router.put("/live/restream", authenticated, express.json(), (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      const parsed = restreamSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(400, "INVALID_REQUEST", parsed.error.issues[0]?.message || "请求内容不完整。");
      }
      database.upsertRestreamTarget({ userId, ...parsed.data });
      sendSuccess(res, { targets: database.listRestreamTargets(userId) });
    } catch (error) { next(error); }
  });

  router.get("/live/restream", authenticated, (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      sendSuccess(res, { targets: database.listRestreamTargets(userId) });
    } catch (error) { next(error); }
  });

  // ───────── SRS 回调(仅内网/本机访问;响应格式按 SRS 约定 {code:0}) ─────────

  /** 开播鉴权:stream 必须是已签发的推流密钥,否则拒绝。 */
  router.post("/live/hooks/on_publish", express.json(), (req, res) => {
    const stream = String(req.body?.stream ?? "");
    const userId = database.userIdForStreamKey(stream);
    if (!userId) {
      logger.warn("live_publish_rejected", { stream: stream.slice(0, 8) });
      res.status(403).json({ code: 1, message: "unknown stream key" });
      return;
    }
    logger.info("live_publish_accepted", { userId });
    res.json({ code: 0 });
  });

  router.post("/live/hooks/on_unpublish", express.json(), (_req, res) => {
    res.json({ code: 0 });
  });

  /** 动态转推:SRS forward backend,按推流密钥返回该用户启用的平台地址。 */
  router.post("/live/hooks/forward", express.json(), (req, res) => {
    const stream = String(req.body?.stream ?? "");
    const urls = database.restreamUrlsForStreamKey(stream);
    logger.info("live_forward_targets", { count: urls.length });
    res.json({ code: 0, data: { urls } });
  });

  /** DVR 录制完成:把 MP4 移入云空间(计 2GB 配额),供回放与 AI 分析。 */
  router.post("/live/hooks/on_dvr", express.json(), (req, res) => {
    try {
      const stream = String(req.body?.stream ?? "");
      const file = String(req.body?.file ?? "");
      const userId = database.userIdForStreamKey(stream);
      if (!userId || !file) {
        res.json({ code: 0 });  // 不阻塞 SRS;问题记日志
        logger.warn("live_dvr_skipped", { reason: "unknown stream or empty file" });
        return;
      }
      // SRS 容器内路径 /dvr/... → 宿主机 dataDir/live-dvr/...(防目录穿越)
      const relative = file.replace(/^\.?\/?dvr\//, "").replaceAll("..", "");
      const hostPath = path.join(dvrRoot, relative);
      if (!hostPath.startsWith(dvrRoot) || !fs.existsSync(hostPath)) {
        logger.warn("live_dvr_missing_file", { relative });
        res.json({ code: 0 });
        return;
      }
      const sizeBytes = fs.statSync(hostPath).size;
      const used = database.storageUsage(userId).totalBytes;
      if (used + sizeBytes > env.storageQuotaBytes) {
        logger.warn("live_dvr_over_quota", { userId, sizeBytes });
        res.json({ code: 0, message: "over quota, recording kept in dvr folder" });
        return;
      }
      const filename = `${path.basename(hostPath, path.extname(hostPath))}-${Date.now()}.mp4`;
      fs.renameSync(hostPath, videoStorage.uploadedPath(filename));
      const video = database.createVideo({
        userId,
        title: `直播录像 ${new Date().toLocaleString("zh-CN", { hour12: false })}`,
        courtName: "Kwils 云直播",
        durationSeconds: 0,
        storageFilename: filename,
        mimeType: "video/mp4",
        sizeBytes
      });
      // 封面尽力生成,失败不影响入库
      void videoCoverService.generate(filename)
        .then((cover) => {
          if (cover) database.createVideoCover({ videoId: video.id, storageFilename: cover.filename, mimeType: cover.mimeType });
        })
        .catch(() => { /* ignore */ });
      logger.info("live_dvr_ingested", { userId, videoId: video.id, sizeBytes });
      res.json({ code: 0 });
    } catch (error) {
      logger.error("live_dvr_failed", { error: String(error) });
      res.json({ code: 0 });  // 永不让 SRS 因我们报错而中断推流
    }
  });

  return router;
}
