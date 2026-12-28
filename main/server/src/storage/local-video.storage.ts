import fs from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import { AppError } from "../errors/app-error.js";

const allowedTypes = new Map([
  ["video/quicktime", "mov"],
  ["video/mp4", "mp4"],
  ["application/octet-stream", "mov"]
]);

const allowedImageTypes = new Map([
  ["image/jpeg", "jpg"],
  ["image/png", "png"],
  ["image/heic", "heic"],
  ["image/webp", "webp"],
  ["image/gif", "gif"]
]);

export class LocalVideoStorage {
  readonly uploadDirectory: string;
  readonly aiExportDirectory: string;
  readonly coverDirectory: string;
  readonly imageDirectory: string;
  readonly renditionDirectory: string;

  constructor(dataDirectory: string) {
    this.uploadDirectory = path.join(dataDirectory, "uploads");
    this.aiExportDirectory = path.join(dataDirectory, "ai-exports");
    this.coverDirectory = path.join(dataDirectory, "video-covers");
    this.imageDirectory = path.join(dataDirectory, "images");
    this.renditionDirectory = path.join(dataDirectory, "media-renditions");
    fs.mkdirSync(this.uploadDirectory, { recursive: true });
    fs.mkdirSync(this.aiExportDirectory, { recursive: true });
    fs.mkdirSync(this.coverDirectory, { recursive: true });
    fs.mkdirSync(this.imageDirectory, { recursive: true });
    fs.mkdirSync(this.renditionDirectory, { recursive: true });
  }

  saveImage(data: Buffer, mimeType: string): { filename: string; sizeBytes: number; mimeType: string } {
    const fileExtension = allowedImageTypes.get(mimeType);
    if (!fileExtension) {
      throw new AppError(415, "UNSUPPORTED_IMAGE_TYPE", "仅支持 JPG / PNG / HEIC / WEBP / GIF 图片。");
    }
    if (data.length === 0) {
      throw new AppError(400, "EMPTY_IMAGE", "上传的图片文件为空。");
    }
    const filename = `${randomUUID()}.${fileExtension}`;
    fs.writeFileSync(path.join(this.imageDirectory, filename), data, { flag: "wx" });
    return { filename, sizeBytes: data.length, mimeType };
  }

  imagePath(filename: string): string {
    return path.join(this.imageDirectory, path.basename(filename));
  }

  save(data: Buffer, mimeType: string): { filename: string; sizeBytes: number; mimeType: string } {
    const fileExtension = allowedTypes.get(mimeType);
    if (!fileExtension) {
      throw new AppError(415, "UNSUPPORTED_VIDEO_TYPE", "仅支持 MOV 或 MP4 视频。");
    }
    if (data.length === 0) {
      throw new AppError(400, "EMPTY_VIDEO", "上传的视频文件为空。");
    }
    const filename = `${randomUUID()}.${fileExtension}`;
    fs.writeFileSync(path.join(this.uploadDirectory, filename), data, { flag: "wx" });
    return { filename, sizeBytes: data.length, mimeType };
  }

  adoptFile(sourcePath: string, mimeType: string): { filename: string; sizeBytes: number; mimeType: string } {
    const fileExtension = allowedTypes.get(mimeType);
    if (!fileExtension) {
      throw new AppError(415, "UNSUPPORTED_VIDEO_TYPE", "仅支持 MOV 或 MP4 视频。");
    }
    const sizeBytes = fs.statSync(sourcePath).size;
    if (sizeBytes === 0) {
      throw new AppError(400, "EMPTY_VIDEO", "上传的视频文件为空。");
    }
    const filename = `${randomUUID()}.${fileExtension}`;
    fs.renameSync(sourcePath, path.join(this.uploadDirectory, filename));
    return { filename, sizeBytes, mimeType };
  }

  uploadedPath(filename: string): string {
    return path.join(this.uploadDirectory, path.basename(filename));
  }

  aiExportPath(filename: string): string {
    return path.join(this.aiExportDirectory, path.basename(filename));
  }

  coverPath(filename: string): string {
    return path.join(this.coverDirectory, path.basename(filename));
  }

  renditionVideoDirectory(videoId: string): string {
    return path.join(this.renditionDirectory, path.basename(videoId));
  }

  renditionPath(videoId: string, relativePath: string): string {
    const root = path.resolve(this.renditionVideoDirectory(videoId));
    const candidate = path.resolve(root, relativePath);
    if (candidate !== root && !candidate.startsWith(`${root}${path.sep}`)) {
      throw new AppError(400, "INVALID_RENDITION_PATH", "播放文件路径无效。");
    }
    return candidate;
  }
}
