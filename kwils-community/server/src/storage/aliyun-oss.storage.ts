import OSS from "ali-oss";
import { env } from "../config/env.js";
import { logger } from "../utils/logger.js";

export type OSSFolder = "uploads" | "video-covers" | "ai-exports" | "images" | "community-renditions";

/// Aliyun OSS adapter. Activates only when OSS_* env vars are present; otherwise every
/// method is a safe no-op so the backend keeps working purely on local disk (and tests
/// stay green). Secrets are read from env var names only — never hard-coded.
export class AliyunOSS {
  readonly configured: boolean
  private readonly client?: OSS
  private readonly publicBaseURL: string

  constructor() {
    if (env.ossRegion && env.ossAccessKeyId && env.ossAccessKeySecret && env.ossBucket) {
      this.client = new OSS({
        region: env.ossRegion,
        accessKeyId: env.ossAccessKeyId,
        accessKeySecret: env.ossAccessKeySecret,
        bucket: env.ossBucket,
        endpoint: env.ossEndpoint || undefined,
        secure: true
      });
      this.configured = true;
    } else {
      this.configured = false;
    }
    this.publicBaseURL = env.ossPublicBaseURL.replace(/\/$/, "");
  }

  key(folder: OSSFolder, filename: string): string {
    return `${folder}/${filename}`;
  }

  /// Upload a local file to OSS. Failures are logged, not thrown — local storage stays
  /// the source of truth for processing, OSS is the durable + delivery copy.
  async putFile(key: string, localPath: string, mimeType?: string): Promise<boolean> {
    if (!this.client) return false;
    try {
      await this.client.put(key, localPath, mimeType ? { mime: mimeType } : undefined);
      return true;
    } catch (error) {
      logger.warn("oss_put_failed", { key, message: error instanceof Error ? error.message : "unknown" });
      return false;
    }
  }

  /// Download an OSS object to a local path (used to rehydrate a working copy for ffmpeg
  /// when the local file is missing, e.g. after a restart or on a fresh instance).
  async ensureLocal(key: string, localPath: string): Promise<boolean> {
    if (!this.client) return false;
    try {
      await this.client.get(key, localPath);
      return true;
    } catch {
      return false;
    }
  }

  /// Delivery URL for an object: a custom CDN/base URL when provided, otherwise a signed
  /// URL valid for an hour (works for both private and public-read buckets).
  url(key: string): string {
    if (this.publicBaseURL) {
      return `${this.publicBaseURL}/${key}`;
    }
    if (this.client) {
      return this.client.signatureUrl(key, { expires: 3600 });
    }
    return key;
  }

  async remove(key: string): Promise<void> {
    if (!this.client) return;
    try {
      await this.client.delete(key);
    } catch {
      /* ignore */
    }
  }

  async removePrefix(prefix: string): Promise<void> {
    if (!this.client) return;
    try {
      let marker: string | undefined;
      do {
        const result = await this.client.list({ prefix, marker, "max-keys": 1000 }, {});
        const keys = result.objects.map((object) => object.name);
        if (keys.length > 0) {
          await this.client.deleteMulti(keys, { quiet: true });
        }
        marker = result.isTruncated ? result.nextMarker : undefined;
      } while (marker);
    } catch {
      /* local/reference cleanup remains authoritative; retry cloud cleanup out of band */
    }
  }
}
