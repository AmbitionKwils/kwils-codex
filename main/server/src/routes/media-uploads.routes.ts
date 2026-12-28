import express, { Router, type Request, type Response } from "express";
import fs from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import { createHash } from "node:crypto";
import { z } from "zod";
import { AuthService } from "../auth/auth.service.js";
import { env } from "../config/env.js";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";
import { AliyunOSS } from "../storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "../storage/local-video.storage.js";
import { VideoCoverService } from "../video/video-cover.service.js";
import { logger } from "../utils/logger.js";
import { MediaEventBus } from "../media/media-events.js";

function sendSuccess<T>(res: Response, data: T, statusCode = 200): void {
  res.status(statusCode).json({ success: true, data, requestId: res.locals.requestId });
}
const asyncRoute = (fn: (req: Request, res: Response) => Promise<void>) =>
  (req: Request, res: Response, next: (err?: unknown) => void) => { fn(req, res).catch(next); };

const DEFAULT_PART_SIZE = 5 * 1024 * 1024;
const MAX_PART_BYTES = 16 * 1024 * 1024;

const initiateSchema = z.object({
  fileName: z.string().trim().min(1).max(200),
  totalBytes: z.number().int().positive(),
  partSize: z.number().int().positive().max(MAX_PART_BYTES).optional(),
  mimeType: z.string().max(80).optional(),
  title: z.string().max(200).optional(),
  courtName: z.string().max(200).optional(),
  durationSeconds: z.number().nonnegative().optional(),
  assetId: z.string().uuid(),
  contentIdentifier: z.string().regex(/^[a-f0-9]{64}$/),
  checksumSHA256: z.string().regex(/^[a-f0-9]{64}$/),
});

/**
 * 分片可续传上传(断点续传):
 *   initiate → (PUT part × N,可乱序/可重传) → complete(组装→落盘云空间→建视频) | abort
 * 续传:断网后用 GET /:id 查已收到的分片,只补缺失的;服务端按分片文件存在性判断。
 */
export function createMediaUploadsRouter(
  database: KwilsDatabase,
  authService: AuthService,
  videoStorage: LocalVideoStorage,
  videoCoverService: VideoCoverService,
  oss: AliyunOSS,
  eventBus: MediaEventBus = new MediaEventBus()
): Router {
  const router = Router();
  const authenticated = requireAuth(authService);
  const baseDir = path.join(env.dataDir, "uploads-multipart");

  const sessionDir = (id: string) => path.join(baseDir, id);
  const partPath = (id: string, index: number) => path.join(sessionDir(id), `part-${index}`);

  function ownedSession(req: Request, id: string) {
    if (!/^[0-9a-f-]{36}$/i.test(id)) throw new AppError(400, "BAD_UPLOAD_ID", "上传会话 ID 无效。");
    const session = database.getUploadSession(id);
    if (!session) throw new AppError(404, "UPLOAD_NOT_FOUND", "上传会话不存在或已完成。");
    if (session.user_id !== (req as AuthenticatedRequest).auth.id) {
      throw new AppError(403, "UPLOAD_FORBIDDEN", "无权操作该上传会话。");
    }
    return session;
  }

  function receivedParts(id: string): number[] {
    const dir = sessionDir(id);
    if (!fs.existsSync(dir)) return [];
    return fs.readdirSync(dir)
      .map((f) => /^part-(\d+)$/.exec(f))
      .filter((m): m is RegExpExecArray => Boolean(m))
      .map((m) => Number(m[1]))
      .sort((a, b) => a - b);
  }

  function expectedPartCount(session: { total_bytes: number; part_size: number }): number {
    return Math.ceil(session.total_bytes / session.part_size);
  }

  function expectedPartLength(session: { total_bytes: number; part_size: number }, index: number): number {
    const count = expectedPartCount(session);
    if (index < 0 || index >= count) return 0;
    if (index === count - 1) return session.total_bytes - session.part_size * index;
    return session.part_size;
  }

  router.post("/media/uploads/initiate", authenticated, asyncRoute(async (req, res) => {
    const body = initiateSchema.parse(req.body ?? {});
    const userId = (req as AuthenticatedRequest).auth.id;

    const used = database.storageUsage(userId).totalBytes;
    const quotaBytes = database.storageQuotaBytesForUser(userId);
    if (used + body.totalBytes > quotaBytes) {
      throw new AppError(413, "STORAGE_QUOTA_EXCEEDED",
        `云空间不足:已用 ${(used / 1048576).toFixed(0)}MB,无法再上传该视频。`);
    }

    const existing = database.findUploadSessionForAsset(userId, body.assetId);
    if (existing) {
      if (existing.total_bytes !== body.totalBytes || existing.content_identifier !== body.contentIdentifier) {
        throw new AppError(409, "ASSET_UPLOAD_CONFLICT", "同一资产已有不同内容的上传会话。");
      }
      sendSuccess(res, {
        uploadId: existing.id,
        partSize: existing.part_size,
        receivedParts: receivedParts(existing.id)
      });
      return;
    }

    const id = randomUUID();
    const partSize = body.partSize ?? DEFAULT_PART_SIZE;
    fs.mkdirSync(sessionDir(id), { recursive: true });
    database.createUploadSession({
      id, userId, fileName: body.fileName, totalBytes: body.totalBytes, partSize,
      mimeType: body.mimeType ?? "video/mp4", title: body.title ?? "Kwils 录像",
      courtName: body.courtName ?? "未命名球场", durationSeconds: body.durationSeconds ?? 0,
      assetId: body.assetId, contentIdentifier: body.contentIdentifier,
      checksumSHA256: body.checksumSHA256,
    });
    sendSuccess(res, { uploadId: id, partSize, receivedParts: [] as number[] }, 201);
  }));

  router.get("/media/uploads/:id", authenticated, asyncRoute(async (req, res) => {
    const session = ownedSession(req, String(req.params.id));
    sendSuccess(res, { uploadId: session.id, totalBytes: session.total_bytes, partSize: session.part_size, receivedParts: receivedParts(session.id) });
  }));

  router.put("/media/uploads/:id/part/:index", authenticated,
    express.raw({ type: () => true, limit: MAX_PART_BYTES }),
    asyncRoute(async (req, res) => {
      const session = ownedSession(req, String(req.params.id));
      const index = Number(String(req.params.index));
      if (!Number.isInteger(index) || index < 0 || index >= expectedPartCount(session)) {
        throw new AppError(400, "BAD_PART_INDEX", "分片序号无效。");
      }
      if (!Buffer.isBuffer(req.body) || req.body.length === 0) {
        throw new AppError(400, "EMPTY_PART", "分片内容为空。");
      }
      const expectedLength = expectedPartLength(session, index);
      if (req.body.length !== expectedLength) {
        throw new AppError(400, "BAD_PART_SIZE", `分片大小不匹配:需要 ${expectedLength} 字节。`);
      }
      fs.writeFileSync(partPath(session.id, index), req.body);
      sendSuccess(res, { index, receivedCount: receivedParts(session.id).length });
    }));

  router.post("/media/uploads/:id/complete", authenticated, asyncRoute(async (req, res) => {
    const session = ownedSession(req, String(req.params.id));
    const totalParts = Number((req.body ?? {}).totalParts);
    if (!Number.isInteger(totalParts) || totalParts <= 0) {
      throw new AppError(400, "BAD_TOTAL_PARTS", "totalParts 无效。");
    }
    if (totalParts !== expectedPartCount(session)) {
      throw new AppError(400, "BAD_TOTAL_PARTS", "totalParts 与上传会话声明的文件大小不匹配。");
    }
    const have = new Set(receivedParts(session.id));
    const missing: number[] = [];
    for (let i = 0; i < totalParts; i++) if (!have.has(i)) missing.push(i);
    if (missing.length > 0) {
      throw new AppError(409, "PARTS_MISSING", `还缺 ${missing.length} 个分片,请补传后再完成。`);
    }

    const assembledPath = path.join(sessionDir(session.id), "assembled.upload");
    const destination = fs.openSync(assembledPath, "wx");
    const hasher = createHash("sha256");
    let assembledBytes = 0;
    try {
      for (let i = 0; i < totalParts; i++) {
        const part = fs.readFileSync(partPath(session.id, i));
        fs.writeSync(destination, part);
        hasher.update(part);
        assembledBytes += part.length;
      }
    } finally {
      fs.closeSync(destination);
    }
    if (assembledBytes !== session.total_bytes) {
      fs.rmSync(assembledPath, { force: true });
      throw new AppError(400, "BAD_UPLOAD_SIZE", "组装后文件大小与上传会话声明不一致。");
    }
    const actualChecksum = hasher.digest("hex");
    const requestedChecksum = String((req.body ?? {}).checksumSHA256 ?? "");
    if (requestedChecksum !== session.checksum_sha256 || actualChecksum !== session.checksum_sha256) {
      fs.rmSync(assembledPath, { force: true });
      throw new AppError(422, "UPLOAD_INTEGRITY_FAILED", "上传内容完整性校验失败，请重新上传。");
    }

    const userId = (req as AuthenticatedRequest).auth.id;
    const used = database.storageUsage(userId).totalBytes;
    const quotaBytes = database.storageQuotaBytesForUser(userId);
    if (used + assembledBytes > quotaBytes) {
      fs.rmSync(assembledPath, { force: true });
      throw new AppError(413, "STORAGE_QUOTA_EXCEEDED", "云空间不足,无法完成上传。");
    }

    const stored = videoStorage.adoptFile(assembledPath, session.mime_type || "video/mp4");
    const video = database.createVideo({
      userId, title: session.title, courtName: session.court_name,
      durationSeconds: Number.isFinite(session.duration_seconds) ? Math.max(0, session.duration_seconds) : 0,
      storageFilename: stored.filename, mimeType: stored.mimeType, sizeBytes: stored.sizeBytes,
    });
    database.enqueueMediaPipeline({ userId, videoId: video.id, sourceAssetId: session.asset_id ?? undefined });
    const cover = await videoCoverService.generate(stored.filename);
    if (cover) database.createVideoCover({ videoId: video.id, storageFilename: cover.filename, mimeType: cover.mimeType });
    if (oss.configured) {
      await oss.putFile(oss.key("uploads", stored.filename), videoStorage.uploadedPath(stored.filename), stored.mimeType);
      if (cover) await oss.putFile(oss.key("video-covers", cover.filename), videoStorage.coverPath(cover.filename), cover.mimeType);
    }

    fs.rmSync(sessionDir(session.id), { recursive: true, force: true });
    database.recordUploadTermination({ id: session.id, userId, state: "completed", videoId: video.id });
    database.deleteUploadSession(session.id);
    database.insertMediaAudit({
      userId, actor: "user", action: "upload.complete", subjectType: "UploadSession",
      subjectId: session.id, detail: `video_id=${video.id}; bytes=${assembledBytes}; integrity=sha256`
    });
    eventBus.publish("media_upload.updated", { id: session.id, userId, state: "completed", videoId: video.id });
    logger.info("media_multipart_completed", { videoId: video.id, parts: totalParts, bytes: assembledBytes });
    sendSuccess(res, { videoId: video.id, integrityVerified: true, ...video, hasCover: Boolean(cover), coverPath: cover ? `/videos/${video.id}/cover` : null }, 201);
  }));

  router.post("/media/uploads/:id/abort", authenticated, asyncRoute(async (req, res) => {
    const id = String(req.params.id);
    if (!/^[0-9a-f-]{36}$/i.test(id)) throw new AppError(400, "BAD_UPLOAD_ID", "上传会话 ID 无效。");
    const userId = (req as AuthenticatedRequest).auth.id;
    const session = database.getUploadSession(id);
    if (!session) {
      const terminal = database.getUploadTermination(id);
      if (!terminal) throw new AppError(404, "UPLOAD_NOT_FOUND", "上传会话不存在。");
      if (terminal.user_id !== userId) throw new AppError(403, "UPLOAD_FORBIDDEN", "无权操作该上传会话。");
      if (terminal.state === "completed") {
        throw new AppError(409, "UPLOAD_ALREADY_COMPLETED", "上传已经完成，不能再中止。云端录像不会被删除。");
      }
      sendSuccess(res, { aborted: true, alreadyAborted: true });
      return;
    }
    if (session.user_id !== userId) throw new AppError(403, "UPLOAD_FORBIDDEN", "无权操作该上传会话。");
    fs.rmSync(sessionDir(session.id), { recursive: true, force: true });
    database.recordUploadTermination({ id: session.id, userId, state: "aborted" });
    database.deleteUploadSession(session.id);
    database.insertMediaAudit({
      userId, actor: "user", action: "upload.abort", subjectType: "UploadSession",
      subjectId: session.id, detail: `bytes=${session.total_bytes}`
    });
    eventBus.publish("media_upload.updated", { id: session.id, userId, state: "aborted" });
    sendSuccess(res, { aborted: true, alreadyAborted: false });
  }));

  return router;
}
