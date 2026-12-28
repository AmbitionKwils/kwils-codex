import { execFile } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { promisify } from "node:util";
import { env } from "../config/env.js";
import { KwilsDatabase, type ClaimedMediaProcessingJob } from "../db/database.js";
import { AliyunOSS } from "../storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "../storage/local-video.storage.js";
import { logger } from "../utils/logger.js";

const runFile = promisify(execFile);
const processorVersion = "kwils-ffmpeg-hls-v1";

type ProbeResult = {
  duration: number;
  width: number;
  height: number;
};

type WorkerOptions = {
  ffmpegPath?: string;
  ffprobePath?: string;
  pollMilliseconds?: number;
};

export class LocalMediaWorker {
  private readonly ffmpegPath: string;
  private readonly ffprobePath: string;
  private readonly pollMilliseconds: number;
  private timer?: NodeJS.Timeout;
  private stopped = true;
  private processing = false;

  constructor(
    private readonly database: KwilsDatabase,
    private readonly storage: LocalVideoStorage,
    private readonly oss: AliyunOSS,
    options: WorkerOptions = {}
  ) {
    this.ffmpegPath = options.ffmpegPath ?? env.ffmpegPath;
    this.ffprobePath = options.ffprobePath ?? env.ffprobePath;
    this.pollMilliseconds = options.pollMilliseconds ?? env.mediaWorkerPollMs;
  }

  get isRunning(): boolean {
    return !this.stopped;
  }

  start(): void {
    if (!this.stopped) return;
    this.stopped = false;
    void this.tick();
  }

  stop(): void {
    this.stopped = true;
    if (this.timer) clearTimeout(this.timer);
    this.timer = undefined;
  }

  async processNext(): Promise<boolean> {
    if (this.processing) return false;
    const job = this.database.claimNextMediaProcessingJob(processorVersion);
    if (!job) return false;
    this.processing = true;
    try {
      await this.process(job);
      logger.info("community_media_ready", { jobId: job.jobId, videoId: job.videoId, processorVersion });
    } catch (error) {
      const errorCode = error instanceof WorkerFailure ? error.code : "MEDIA_PROCESSING_FAILED";
      this.database.failClaimedMediaProcessingJob(job.jobId, errorCode);
      logger.error("community_media_failed", { jobId: job.jobId, videoId: job.videoId, errorCode });
    } finally {
      this.processing = false;
    }
    return true;
  }

  private async tick(): Promise<void> {
    if (this.stopped) return;
    const processed = await this.processNext();
    if (this.stopped) return;
    this.timer = setTimeout(() => void this.tick(), processed ? 0 : this.pollMilliseconds);
  }

  private async process(job: ClaimedMediaProcessingJob): Promise<void> {
    const sourcePath = await this.resolveSource(job);
    this.database.updateMediaProcessingProgress(job.jobId, "validate", 0.08);
    const sourceProbe = await this.probe(sourcePath);
    if (sourceProbe.duration <= 0 || sourceProbe.width <= 0 || sourceProbe.height <= 0) {
      throw new WorkerFailure("MEDIA_VALIDATION_FAILED");
    }

    const finalDirectory = this.storage.renditionVideoDirectory(job.videoId);
    if (!this.validOutput(finalDirectory)) {
      await this.render(job, sourcePath, sourceProbe.duration, finalDirectory);
    }
    const proxyPath = path.join(finalDirectory, "proxy.mp4");
    const proxyProbe = await this.probe(proxyPath);
    const files = recursiveFiles(finalDirectory);
    if (!this.validOutput(finalDirectory) || files.length < 5) {
      throw new WorkerFailure("MEDIA_OUTPUT_INVALID");
    }

    if (this.oss.configured) {
      for (const file of files) {
        const relativePath = path.relative(finalDirectory, file).split(path.sep).join("/");
        const uploaded = await this.oss.putFile(
          this.oss.key("community-renditions", `${job.videoId}/${relativePath}`),
          file,
          renditionMimeType(relativePath)
        );
        if (!uploaded) throw new WorkerFailure("MEDIA_RENDITION_UPLOAD_FAILED");
      }
    }

    this.database.updateMediaProcessingProgress(job.jobId, "ready", 0.99);
    const hlsFiles = files.filter((file) => file !== proxyPath && !file.endsWith("thumbnail.jpg") && !file.endsWith("poster.jpg"));
    const completed = this.database.completeMediaProcessingJob({
      jobId: job.jobId,
      userId: job.userId,
      videoId: job.videoId,
      variantId: job.variantId,
      processorVersion,
      hlsManifestPath: "master.m3u8",
      hlsSizeBytes: totalSize(hlsFiles),
      hlsChecksumSHA256: await checksumFiles(hlsFiles, finalDirectory),
      proxyPath: "proxy.mp4",
      proxySizeBytes: fs.statSync(proxyPath).size,
      proxyChecksumSHA256: await checksumFile(proxyPath),
      thumbnailPath: "thumbnail.jpg",
      thumbnailSizeBytes: fs.statSync(path.join(finalDirectory, "thumbnail.jpg")).size,
      thumbnailChecksumSHA256: await checksumFile(path.join(finalDirectory, "thumbnail.jpg")),
      posterPath: "poster.jpg",
      posterSizeBytes: fs.statSync(path.join(finalDirectory, "poster.jpg")).size,
      posterChecksumSHA256: await checksumFile(path.join(finalDirectory, "poster.jpg")),
      durationSeconds: proxyProbe.duration
    });
    if (!completed) throw new WorkerFailure("MEDIA_JOB_COMMIT_FAILED");
  }

  private async resolveSource(job: ClaimedMediaProcessingJob): Promise<string> {
    const sourcePath = this.storage.uploadedPath(job.sourceStorageFilename);
    if (fs.existsSync(sourcePath)) return sourcePath;
    if (this.oss.configured) {
      const restored = await this.oss.ensureLocal(
        this.oss.key("uploads", job.sourceStorageFilename),
        sourcePath
      );
      if (restored && fs.existsSync(sourcePath)) return sourcePath;
    }
    throw new WorkerFailure("MEDIA_SOURCE_MISSING");
  }

  private async render(
    job: ClaimedMediaProcessingJob,
    sourcePath: string,
    duration: number,
    finalDirectory: string
  ): Promise<void> {
    const temporaryDirectory = fs.mkdtempSync(path.join(this.storage.renditionDirectory, `.${job.videoId}-`));
    try {
      const proxyPath = path.join(temporaryDirectory, "proxy.mp4");
      this.database.updateMediaProcessingProgress(job.jobId, "transcode", 0.2);
      await this.ffmpeg([
        "-i", sourcePath,
        "-map", "0:v:0", "-map", "0:a:0?",
        "-vf", "scale=w='min(1280,iw)':h='min(1280,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2",
        "-c:v", "libx264", "-preset", "veryfast", "-crf", "22",
        "-maxrate", "3500k", "-bufsize", "7000k", "-pix_fmt", "yuv420p",
        "-g", "60", "-keyint_min", "60", "-sc_threshold", "0",
        "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart",
        proxyPath
      ]);

      const frameTime = Math.max(0, Math.min(duration * 0.2, Math.max(0, duration - 0.05))).toFixed(3);
      this.database.updateMediaProcessingProgress(job.jobId, "thumbnail", 0.48);
      await this.ffmpeg([
        "-ss", frameTime, "-i", proxyPath, "-frames:v", "1",
        "-vf", "scale=480:480:force_original_aspect_ratio=decrease", "-q:v", "3",
        path.join(temporaryDirectory, "thumbnail.jpg")
      ]);
      this.database.updateMediaProcessingProgress(job.jobId, "poster", 0.58);
      await this.ffmpeg([
        "-ss", frameTime, "-i", proxyPath, "-frames:v", "1",
        "-vf", "scale=w='min(1280,iw)':h='min(1280,ih)':force_original_aspect_ratio=decrease", "-q:v", "2",
        path.join(temporaryDirectory, "poster.jpg")
      ]);

      const mediaDirectory = path.join(temporaryDirectory, "720p");
      fs.mkdirSync(mediaDirectory, { recursive: true });
      this.database.updateMediaProcessingProgress(job.jobId, "playback_rendition", 0.68);
      await this.ffmpeg([
        "-i", proxyPath, "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy",
        "-hls_time", "4", "-hls_playlist_type", "vod", "-hls_flags", "independent_segments",
        "-hls_segment_filename", path.join(mediaDirectory, "segment-%05d.ts"),
        path.join(mediaDirectory, "index.m3u8")
      ]);
      const probe = await this.probe(proxyPath);
      fs.writeFileSync(path.join(temporaryDirectory, "master.m3u8"), [
        "#EXTM3U",
        "#EXT-X-VERSION:3",
        "#EXT-X-INDEPENDENT-SEGMENTS",
        `#EXT-X-STREAM-INF:BANDWIDTH=3800000,AVERAGE-BANDWIDTH=2500000,RESOLUTION=${probe.width}x${probe.height}`,
        "720p/index.m3u8",
        ""
      ].join("\n"));

      if (!this.validOutput(temporaryDirectory)) throw new WorkerFailure("MEDIA_OUTPUT_INVALID");
      fs.rmSync(finalDirectory, { recursive: true, force: true });
      fs.renameSync(temporaryDirectory, finalDirectory);
    } catch (error) {
      fs.rmSync(temporaryDirectory, { recursive: true, force: true });
      if (error instanceof WorkerFailure) throw error;
      throw new WorkerFailure("MEDIA_TRANSCODE_FAILED");
    }
  }

  private validOutput(directory: string): boolean {
    const required = [
      "master.m3u8",
      "720p/index.m3u8",
      "proxy.mp4",
      "thumbnail.jpg",
      "poster.jpg"
    ];
    if (!required.every((relativePath) => fileHasBytes(path.join(directory, relativePath)))) return false;
    const segments = fs.readdirSync(path.join(directory, "720p"), { withFileTypes: true })
      .filter((entry) => entry.isFile() && entry.name.endsWith(".ts"));
    return segments.length > 0;
  }

  private async probe(filePath: string): Promise<ProbeResult> {
    try {
      const { stdout } = await runFile(this.ffprobePath, [
        "-v", "error", "-select_streams", "v:0",
        "-show_entries", "stream=width,height:format=duration", "-of", "json", filePath
      ], { maxBuffer: 4 * 1024 * 1024 });
      const parsed = JSON.parse(stdout) as {
        streams?: Array<{ width?: number; height?: number }>;
        format?: { duration?: string };
      };
      return {
        duration: Number(parsed.format?.duration ?? 0),
        width: Number(parsed.streams?.[0]?.width ?? 0),
        height: Number(parsed.streams?.[0]?.height ?? 0)
      };
    } catch {
      throw new WorkerFailure("MEDIA_VALIDATION_FAILED");
    }
  }

  private async ffmpeg(argumentsList: string[]): Promise<void> {
    await runFile(this.ffmpegPath, ["-hide_banner", "-loglevel", "error", "-y", ...argumentsList], {
      maxBuffer: 16 * 1024 * 1024
    });
  }
}

class WorkerFailure extends Error {
  constructor(readonly code: string) {
    super(code);
  }
}

function recursiveFiles(directory: string): string[] {
  const files: string[] = [];
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    const candidate = path.join(directory, entry.name);
    if (entry.isDirectory()) files.push(...recursiveFiles(candidate));
    if (entry.isFile()) files.push(candidate);
  }
  return files.sort();
}

function fileHasBytes(filePath: string): boolean {
  try {
    return fs.statSync(filePath).isFile() && fs.statSync(filePath).size > 0;
  } catch {
    return false;
  }
}

function totalSize(files: string[]): number {
  return files.reduce((total, file) => total + fs.statSync(file).size, 0);
}

async function checksumFile(filePath: string): Promise<string> {
  const hasher = createHash("sha256");
  await new Promise<void>((resolve, reject) => {
    const stream = fs.createReadStream(filePath);
    stream.on("data", (chunk) => hasher.update(chunk));
    stream.on("error", reject);
    stream.on("end", resolve);
  });
  return hasher.digest("hex");
}

async function checksumFiles(files: string[], root: string): Promise<string> {
  const hasher = createHash("sha256");
  for (const file of files) {
    hasher.update(path.relative(root, file).split(path.sep).join("/"));
    hasher.update(await checksumFile(file));
  }
  return hasher.digest("hex");
}

function renditionMimeType(filePath: string): string {
  if (filePath.endsWith(".m3u8")) return "application/vnd.apple.mpegurl";
  if (filePath.endsWith(".ts")) return "video/mp2t";
  if (filePath.endsWith(".mp4")) return "video/mp4";
  if (filePath.endsWith(".jpg")) return "image/jpeg";
  return "application/octet-stream";
}
