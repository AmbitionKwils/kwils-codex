import express, { Router, type Response } from "express";
import fs from "node:fs";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { AuthService } from "../auth/auth.service.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";
import { AliyunOSS } from "../storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "../storage/local-video.storage.js";

function sendSuccess<T>(res: Response, data: T, statusCode = 200): void {
  res.status(statusCode).json({ success: true, data, requestId: res.locals.requestId });
}

function decodeHeader(value: string | undefined): string {
  if (!value) return "";
  try { return decodeURIComponent(value); } catch { return ""; }
}

/**
 * 云空间:每用户 quotaBytes 免费空间(视频 + 图片共同计入)。
 * 挂载在根路径,提供 /storage/* 接口。
 */
export function createStorageRouter(
  database: KwilsDatabase,
  authService: AuthService,
  videoStorage: LocalVideoStorage,
  oss: AliyunOSS,
  defaultQuotaBytes: number,
  uploadMaxBytes: number
): Router {
  const router = Router();
  const authenticated = requireAuth(authService);

  // 用量概览
  router.get("/storage/usage", authenticated, (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      const u = database.storageUsage(userId);
      const quotaBytes = database.storageQuotaBytesForUser(userId) || defaultQuotaBytes;
      sendSuccess(res, { ...u, quotaBytes, availableBytes: Math.max(0, quotaBytes - u.totalBytes) });
    } catch (error) { next(error); }
  });

  // 统一文件列表(视频 + 图片),按时间倒序
  router.get("/storage/files", authenticated, (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      const videos = database.listVideos(userId).map((v) => ({
        id: v.id, type: "video" as const, title: v.title, sizeBytes: v.sizeBytes,
        durationSeconds: v.duration, mimeType: "video", createdAt: v.createdAt,
        thumbUrl: `/videos/${v.id}/cover`, fileUrl: `/videos/${v.id}/file`,
      }));
      const images = database.listUserFiles(userId).map((f) => ({
        id: f.id, type: "image" as const, title: f.title, sizeBytes: f.size_bytes,
        durationSeconds: 0, mimeType: f.mime_type, createdAt: f.created_at,
        thumbUrl: `/storage/images/${f.id}`, fileUrl: `/storage/images/${f.id}`,
      }));
      const files = [...videos, ...images].sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));
      sendSuccess(res, { files });
    } catch (error) { next(error); }
  });

  // 上传图片(配额校验)
  router.post(
    "/storage/images",
    authenticated,
    express.raw({ type: ["image/jpeg", "image/png", "image/heic", "image/webp", "image/gif"], limit: uploadMaxBytes }),
    async (req, res, next) => {
      try {
        const userId = (req as AuthenticatedRequest).auth.id;
        if (!Buffer.isBuffer(req.body) || req.body.length === 0) {
          throw new AppError(415, "UNSUPPORTED_IMAGE_TYPE", "请上传 JPG / PNG / HEIC / WEBP / GIF 图片。");
        }
        const used = database.storageUsage(userId).totalBytes;
        const quotaBytes = database.storageQuotaBytesForUser(userId) || defaultQuotaBytes;
        if (used + req.body.length > quotaBytes) {
          throw new AppError(413, "STORAGE_QUOTA_EXCEEDED",
            `云空间不足:已用 ${(used / 1048576).toFixed(0)}MB / ${(quotaBytes / 1073741824).toFixed(0)}GB,无法再存入该文件。请先删除部分文件。`);
        }
        const stored = videoStorage.saveImage(req.body, req.header("content-type") || "");
        const file = database.createUserFile({
          userId, kind: "image",
          title: decodeHeader(req.header("x-file-title")) || "图片",
          storageFilename: stored.filename, mimeType: stored.mimeType, sizeBytes: stored.sizeBytes,
        });
        if (oss.configured) {
          await oss.putFile(oss.key("images", stored.filename), videoStorage.imagePath(stored.filename), stored.mimeType);
        }
        sendSuccess(res, {
          id: file.id, type: "image", title: file.title, sizeBytes: file.size_bytes,
          mimeType: file.mime_type, createdAt: file.created_at,
          thumbUrl: `/storage/images/${file.id}`, fileUrl: `/storage/images/${file.id}`,
        }, 201);
      } catch (error) { next(error); }
    }
  );

  // 取图片(owner-only)
  router.get("/storage/images/:id", authenticated, (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      const file = database.userFile(String(req.params.id), userId);
      if (!file) throw new AppError(404, "FILE_NOT_FOUND", "找不到这个文件。");
      if (oss.configured) {
        res.redirect(oss.url(oss.key("images", file.storage_filename)));
        return;
      }
      const filePath = videoStorage.imagePath(file.storage_filename);
      if (!fs.existsSync(filePath)) throw new AppError(404, "FILE_NOT_FOUND", "图片文件不存在。");
      res.type(file.mime_type).sendFile(filePath);
    } catch (error) { next(error); }
  });

  // 已发布社区图片只读取流；private 帖仍走上面的 owner-only 鉴权路径。
  router.get("/storage/images/:id/public", (req, res, next) => {
    try {
      const file = database.publicUserFile(String(req.params.id));
      if (!file) throw new AppError(404, "FILE_NOT_FOUND", "找不到这个已发布图片。");
      res.setHeader("Cache-Control", "public, max-age=86400, immutable");
      if (oss.configured) {
        res.redirect(oss.url(oss.key("images", file.storage_filename)));
        return;
      }
      const filePath = videoStorage.imagePath(file.storage_filename);
      if (!fs.existsSync(filePath)) throw new AppError(404, "FILE_NOT_FOUND", "图片文件不存在。");
      res.type(file.mime_type).sendFile(filePath);
    } catch (error) { next(error); }
  });

  // 统一删除(图片或视频)
  router.delete("/storage/files/:id", authenticated, (req, res, next) => {
    try {
      const userId = (req as AuthenticatedRequest).auth.id;
      const id = String(req.params.id);

      if (database.userFileHasPostDependencies(id, userId)) {
        throw new AppError(409, "MEDIA_HAS_POST_DEPENDENCIES", "图片仍被社区帖子引用，请先删除帖子。");
      }

      const removedImage = database.deleteUserFile(id, userId);
      if (removedImage) {
        try { fs.rmSync(videoStorage.imagePath(removedImage.storageFilename), { force: true }); } catch { /* ignore */ }
        if (oss.configured) void oss.remove(oss.key("images", removedImage.storageFilename));
        sendSuccess(res, { deleted: true, type: "image" });
        return;
      }

      const removedVideo = database.deleteVideo(id, userId);
      if (removedVideo) {
        try { fs.rmSync(videoStorage.uploadedPath(removedVideo.storageFilename), { force: true }); } catch { /* ignore */ }
        if (removedVideo.coverFilename) {
          try { fs.rmSync(videoStorage.coverPath(removedVideo.coverFilename), { force: true }); } catch { /* ignore */ }
        }
        for (const filename of removedVideo.aiExportFilenames) {
          try { fs.rmSync(videoStorage.aiExportPath(filename), { force: true }); } catch { /* ignore */ }
        }
        if (oss.configured) {
          void oss.remove(oss.key("uploads", removedVideo.storageFilename));
          if (removedVideo.coverFilename) void oss.remove(oss.key("video-covers", removedVideo.coverFilename));
          for (const filename of removedVideo.aiExportFilenames) void oss.remove(oss.key("ai-exports", filename));
        }
        sendSuccess(res, { deleted: true, type: "video" });
        return;
      }

      throw new AppError(404, "FILE_NOT_FOUND", "找不到这个文件,或无权删除。");
    } catch (error) { next(error); }
  });

  return router;
}
