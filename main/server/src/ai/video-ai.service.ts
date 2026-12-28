import fs from "node:fs";
import { randomUUID } from "node:crypto";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import sharp from "sharp";
import { z } from "zod";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { AliyunOSS } from "../storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "../storage/local-video.storage.js";

const execFileAsync = promisify(execFile);
const analysisWidth = 160;
const analysisHeight = 90;

export const videoAIStageRequestSchema = z.object({
  jobId: z.string().uuid().optional(),
  videoId: z.string().uuid("请先同步录像后再运行视频 AI。").transform((v) => v.toLowerCase()),
  localRecordingId: z.string().uuid().optional().nullable(),
  targetDurationSeconds: z.union([z.literal(15), z.literal(30), z.literal(60)]).optional().nullable(),
  title: z.string().trim().max(60).optional().nullable(),
  filterStyle: z.enum(["match"]).optional().nullable()
});

export type VideoAIStageRequest = z.infer<typeof videoAIStageRequestSchema>;

type VideoMetadata = {
  width: number;
  height: number;
  durationSeconds: number;
  frameCount?: number;
};

type RGBFrame = {
  timestamp: number;
  data: Buffer;
};

type MotionSample = {
  startSeconds: number;
  endSeconds: number;
  midpointSeconds: number;
  score: number;
};

type LocalRecognitionState = {
  status: "candidate" | "not_detected";
  confidence: number;
  evidence: string;
};

type LocalSemanticRecognitions = {
  smash: LocalRecognitionState;
  defensiveCounter: LocalRecognitionState;
  celebration: LocalRecognitionState;
};

export class LocalVideoAIService {
  constructor(
    private readonly database: KwilsDatabase,
    private readonly storage: LocalVideoStorage,
    private readonly oss?: AliyunOSS
  ) {}

  async detectCourt(input: VideoAIStageRequest, jobId: string, userId: string, signal?: AbortSignal) {
    signal?.throwIfAborted();
    const video = await this.requireVideo(input.videoId, userId);
    const metadata = await probeVideo(video.path, signal);
    const frames = await sampleFrames(video.path, metadata.durationSeconds, 3, signal);
    signal?.throwIfAborted();
    const best = bestCourtRegion(frames);
    const result = {
      videoId: input.videoId,
      metadata,
      courtBounds: best ? scaleBounds(best.bounds, metadata.width, metadata.height) : null,
      confidence: best?.confidence ?? 0,
      frameTimestamp: best?.timestamp ?? null,
      isCourtLikelyVisible: Boolean(best && best.confidence >= 0.35),
      evidence: best
        ? "基于抽帧中绿色/蓝色高饱和球场区域的像素分布估计。"
        : "抽帧中没有检测到稳定的绿色/蓝色球场区域。",
      limitation: "这是本地可解释视觉启发式，不等同于专业球场分割模型。"
    };
    if (result.courtBounds) {
      this.database.createVideoSegment({
        videoId: input.videoId,
        jobId,
        segmentType: "court_region",
        startSeconds: result.frameTimestamp ?? 0,
        durationSeconds: 0,
        confidence: result.confidence,
        labels: ["court-region-candidate"]
      });
    }
    return result;
  }

  async suggestFraming(input: VideoAIStageRequest, jobId: string, userId: string, signal?: AbortSignal) {
    const detection = await this.detectCourt(input, jobId, userId, signal);
    signal?.throwIfAborted();
    const bounds = detection.courtBounds;
    const metadata = detection.metadata;
    const frameCenter = { x: metadata.width / 2, y: metadata.height / 2 };
    const courtCenter = bounds
      ? { x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 }
      : frameCenter;
    const dx = courtCenter.x - frameCenter.x;
    const dy = courtCenter.y - frameCenter.y;
    const pan = bounds ? panAdvice(dx, metadata.width) : "hold";
    const tilt = bounds ? tiltAdvice(dy, metadata.height) : "hold";
    const coverage = bounds ? (bounds.width * bounds.height) / (metadata.width * metadata.height) : 0;
    return {
      videoId: input.videoId,
      metadata,
      courtBounds: bounds,
      isCentered: bounds ? Math.abs(dx) < metadata.width * 0.08 && Math.abs(dy) < metadata.height * 0.08 : false,
      isCourtFullyInFrame: bounds ? bounds.x > 0 && bounds.y > 0
        && bounds.x + bounds.width < metadata.width
        && bounds.y + bounds.height < metadata.height : false,
      coverage,
      pan,
      tilt,
      suitableForHighlights: detection.confidence >= 0.35 && coverage >= 0.25,
      suggestions: framingSuggestions(bounds, pan, tilt, coverage),
      confidence: detection.confidence,
      limitation: detection.limitation
    };
  }

  async analyzeVideo(input: VideoAIStageRequest, jobId: string, userId: string, signal?: AbortSignal) {
    signal?.throwIfAborted();
    const video = await this.requireVideo(input.videoId, userId);
    const metadata = await probeVideo(video.path, signal);
    const frames = await sampleFrames(video.path, metadata.durationSeconds, 12, signal);
    signal?.throwIfAborted();
    const motionSamples = motionSamplesFromFrames(frames);
    const motion = motionSamples.map((sample) => sample.score);
    const averageMotion = average(motion);
    const peakMotion = Math.max(0, ...motion);
    const motionPeaks = topMotionPeaks(motionSamples, 3);
    const segmentDuration = Math.min(Math.max(metadata.durationSeconds * 0.35, 3), 12);
    const peakMidpoint = motionPeaks[0]?.midpointSeconds ?? metadata.durationSeconds * 0.45;
    const startSeconds = boundedClipStart(peakMidpoint - segmentDuration / 2, metadata.durationSeconds, segmentDuration);
    const confidence = Math.min(0.92, 0.28 + peakMotion * 1.8);
    const isLongRallyCandidate = metadata.durationSeconds >= 10 && averageMotion >= 0.035;
    const semanticRecognitions = localSemanticRecognitions(metadata, motionSamples, averageMotion, peakMotion);
    const generatedTags = generatedVideoTags(metadata.durationSeconds, averageMotion, peakMotion, semanticRecognitions);
    const labels = [
      isLongRallyCandidate ? "长回合候选" : "短片段复盘",
      peakMotion >= 0.18 ? "高运动强度候选" : "稳定机位片段",
      averageMotion >= 0.08 ? "节奏变化明显" : "节奏变化较弱",
      ...generatedTags
    ];
    const segments = [];
    if (isLongRallyCandidate) {
      segments.push(this.database.createVideoSegment({
        videoId: input.videoId,
        jobId,
        segmentType: "long_rally_candidate",
        startSeconds: 0,
        durationSeconds: metadata.durationSeconds,
        confidence: Math.min(0.86, 0.42 + averageMotion * 2.2),
        labels: ["长回合候选", "需要人工复核"]
      }));
    }
    const segment = this.database.createVideoSegment({
      videoId: input.videoId,
      jobId,
      segmentType: "highlight_candidate",
      startSeconds,
      durationSeconds: Math.min(segmentDuration, metadata.durationSeconds),
      confidence,
      labels
    });
    segments.push(segment);
    const eventCandidates = buildEventCandidates({
      metadata,
      motionPeaks,
      averageMotion,
      peakMotion,
      highlightSegment: segment,
      isLongRallyCandidate,
      semanticRecognitions
    });
    const videoSummary = buildVideoSummary(metadata, averageMotion, peakMotion, eventCandidates);
    return {
      videoId: input.videoId,
      metadata,
      summary: videoSummary,
      videoSummary,
      averageMotion,
      peakMotion,
      motionPeaks,
      eventCandidates,
      generatedTags,
      segments,
      labels,
      recognitions: {
        longRally: {
          status: isLongRallyCandidate ? "candidate" : "not_detected",
          confidence: isLongRallyCandidate ? Math.min(0.86, 0.42 + averageMotion * 2.2) : Math.max(0.12, averageMotion),
          evidence: isLongRallyCandidate
            ? "视频时长和连续运动强度达到长回合候选阈值。"
            : "视频时长或连续运动强度不足，暂不标记为长回合候选。"
        },
        smash: semanticRecognitions.smash,
        defensiveCounter: semanticRecognitions.defensiveCounter,
        celebration: semanticRecognitions.celebration
      },
      limitation: "长回合、杀球、防守反击、庆祝、精彩片段和标签均基于真实抽帧运动强度的可解释启发式候选；精确姿态、球路和比分语义仍需后续视觉模型确认。"
    };
  }

  async autoEdit(input: VideoAIStageRequest, jobId: string, userId: string, signal?: AbortSignal) {
    signal?.throwIfAborted();
    const video = await this.requireVideo(input.videoId, userId);
    const metadata = await probeVideo(video.path, signal);
    const duration = pickClipDuration(metadata.durationSeconds, input.targetDurationSeconds ?? undefined);
    const start = await chooseHighlightStart(video.path, metadata, duration, signal);
    const clipFilename = `${randomUUID()}-${Math.round(duration)}s.mp4`;
    const coverFilename = `${randomUUID()}-cover.jpg`;
    const clipPath = this.storage.aiExportPath(clipFilename);
    const coverPath = this.storage.aiExportPath(coverFilename);
    const title = cleanOverlayTitle(input.title) || `Kwils ${Math.round(duration)} 秒 AI 高光`;
    const titleOverlayFilename = `${randomUUID()}-title-overlay.png`;
    const titleOverlayPath = this.storage.aiExportPath(titleOverlayFilename);
    const titleBurnedIn = await createTitleOverlay(title, titleOverlayPath);
    const filter = baseVideoFilter();

    await execFileAsync("ffmpeg", autoEditArgs({
      inputPath: video.path,
      outputPath: clipPath,
      overlayPath: titleBurnedIn ? titleOverlayPath : undefined,
      start,
      duration,
      filter,
      mode: "clip"
    }), { signal });
    signal?.throwIfAborted();
    await execFileAsync("ffmpeg", autoEditArgs({
      inputPath: video.path,
      outputPath: coverPath,
      overlayPath: titleBurnedIn ? titleOverlayPath : undefined,
      start: start + Math.min(1, duration / 2),
      duration,
      filter,
      mode: "cover"
    }), { signal });
    signal?.throwIfAborted();

    if (this.oss?.configured) {
      await this.oss.putFile(this.oss.key("ai-exports", clipFilename), clipPath, "video/mp4");
      signal?.throwIfAborted();
      await this.oss.putFile(this.oss.key("ai-exports", coverFilename), coverPath, "image/jpeg");
    }
    signal?.throwIfAborted();

    const clip = this.database.createHighlightClip({
      videoId: input.videoId,
      jobId,
      title,
      durationSeconds: duration,
      storageFilename: clipFilename,
      coverFilename,
      status: "exported"
    });
    return {
      videoId: input.videoId,
      title: clip.title,
      durationSeconds: duration,
      startSeconds: start,
      requestedDurationSeconds: input.targetDurationSeconds ?? null,
      clip,
      render: {
        titleOverlay: title,
        titleOverlayFilename: titleBurnedIn ? titleOverlayFilename : null,
        filterStyle: input.filterStyle ?? "match",
        titleBurnedIn,
        matchFilterApplied: true
      },
      exported: {
        storageFilename: clipFilename,
        coverFilename,
        clipPath,
        coverPath,
        exists: fs.existsSync(clipPath) && fs.existsSync(coverPath)
      },
      limitation: titleBurnedIn
        ? "当前已完成本地标题烧录、赛事感调色和短视频导出；高光片段仍基于运动强度候选，精确球路语义识别需后续视觉模型。"
        : "当前已完成赛事感调色和短视频导出；本机标题叠加组件不可用时会保留标题元数据，精确球路语义识别需后续视觉模型。"
    };
  }

  highlightClipFile(clipId: string, userId: string) {
    const clip = this.database.highlightClipFile(clipId);
    if (!clip || !clip.storage_filename || clip.status !== "exported" || clip.user_id !== userId) {
      throw new AppError(404, "HIGHLIGHT_CLIP_NOT_FOUND", "找不到已导出的 AI 高光片段。");
    }
    return {
      id: clip.id,
      title: clip.title,
      durationSeconds: clip.duration_seconds,
      filename: clip.storage_filename,
      filePath: this.storage.aiExportPath(clip.storage_filename),
      mimeType: "video/mp4"
    };
  }

  highlightClipCover(clipId: string, userId: string) {
    const clip = this.database.highlightClipFile(clipId);
    // Non-owner, unknown clip, unexported clip, and clips without a cover all collapse
    // to the same 404 so this endpoint never leaks whether a clip exists.
    if (!clip || !clip.cover_filename || clip.status !== "exported" || clip.user_id !== userId) {
      throw new AppError(404, "HIGHLIGHT_CLIP_COVER_NOT_FOUND", "找不到这个 AI 高光的封面。");
    }
    return {
      id: clip.id,
      filename: clip.cover_filename,
      filePath: this.storage.aiExportPath(clip.cover_filename),
      mimeType: coverMimeType(clip.cover_filename)
    };
  }

  private async requireVideo(videoId: string, userId: string) {
    const video = this.database.videoFile(videoId);
    if (!video || video.user_id !== userId) {
      throw new AppError(404, "VIDEO_NOT_FOUND", "找不到这段已同步录像，请先上传后再运行视频 AI。");
    }
    const videoPath = this.storage.uploadedPath(video.storage_filename);
    // Rehydrate the working copy from OSS if the local file is gone (restart / fresh instance).
    if (!fs.existsSync(videoPath) && this.oss?.configured) {
      await this.oss.ensureLocal(this.oss.key("uploads", video.storage_filename), videoPath);
    }
    if (!fs.existsSync(videoPath)) {
      throw new AppError(404, "VIDEO_FILE_NOT_FOUND", "本地视频文件不存在，无法运行视频 AI。");
    }
    return { ...video, path: videoPath };
  }
}

function coverMimeType(filename: string): string {
  return filename.toLowerCase().endsWith(".png") ? "image/png" : "image/jpeg";
}

async function probeVideo(videoPath: string, signal?: AbortSignal): Promise<VideoMetadata> {
  const { stdout } = await execFileAsync("ffprobe", [
    "-v", "error",
    "-select_streams", "v:0",
    "-show_entries", "stream=width,height,duration,nb_frames",
    "-of", "json",
    videoPath
  ], { signal });
  const stream = JSON.parse(stdout).streams?.[0] as {
    width?: number;
    height?: number;
    duration?: string;
    nb_frames?: string;
  } | undefined;
  if (!stream?.width || !stream.height) {
    throw new AppError(422, "VIDEO_PROBE_FAILED", "无法读取视频画面信息。");
  }
  return {
    width: stream.width,
    height: stream.height,
    durationSeconds: Math.max(0.1, Number.parseFloat(stream.duration || "0")),
    frameCount: stream.nb_frames ? Number.parseInt(stream.nb_frames, 10) : undefined
  };
}

async function sampleFrames(videoPath: string, durationSeconds: number, count: number, signal?: AbortSignal): Promise<RGBFrame[]> {
  const timestamps = Array.from({ length: count }, (_, index) => (
    Math.min(durationSeconds - 0.05, Math.max(0, ((index + 1) / (count + 1)) * durationSeconds))
  ));
  const frames: RGBFrame[] = [];
  for (const timestamp of timestamps) {
    signal?.throwIfAborted();
    const { stdout } = await execFileAsync("ffmpeg", [
      "-v", "error",
      "-ss", String(timestamp),
      "-i", videoPath,
      "-frames:v", "1",
      "-vf", `scale=${analysisWidth}:${analysisHeight}:force_original_aspect_ratio=decrease,pad=${analysisWidth}:${analysisHeight}:(ow-iw)/2:(oh-ih)/2`,
      "-f", "rawvideo",
      "-pix_fmt", "rgb24",
      "pipe:1"
    ], { encoding: "buffer", maxBuffer: analysisWidth * analysisHeight * 3 + 1024, signal });
    if (Buffer.isBuffer(stdout) && stdout.length >= analysisWidth * analysisHeight * 3) {
      frames.push({ timestamp, data: stdout.subarray(0, analysisWidth * analysisHeight * 3) });
    }
  }
  if (frames.length === 0) {
    throw new AppError(422, "VIDEO_FRAME_EXTRACTION_FAILED", "无法从视频中抽取画面。");
  }
  return frames;
}

function bestCourtRegion(frames: RGBFrame[]) {
  return frames.map((frame) => ({ ...courtRegion(frame.data), timestamp: frame.timestamp }))
    .filter((region) => region.confidence > 0)
    .sort((a, b) => b.confidence - a.confidence)[0];
}

function courtRegion(data: Buffer) {
  let minX = analysisWidth;
  let minY = analysisHeight;
  let maxX = -1;
  let maxY = -1;
  let count = 0;
  for (let y = 0; y < analysisHeight; y += 1) {
    for (let x = 0; x < analysisWidth; x += 1) {
      const offset = (y * analysisWidth + x) * 3;
      const r = data[offset] ?? 0;
      const g = data[offset + 1] ?? 0;
      const b = data[offset + 2] ?? 0;
      if (isCourtLikePixel(r, g, b)) {
        minX = Math.min(minX, x);
        minY = Math.min(minY, y);
        maxX = Math.max(maxX, x);
        maxY = Math.max(maxY, y);
        count += 1;
      }
    }
  }
  if (count < analysisWidth * analysisHeight * 0.04) {
    return { confidence: 0, bounds: { x: 0, y: 0, width: 0, height: 0 } };
  }
  const width = maxX - minX + 1;
  const height = maxY - minY + 1;
  const areaRatio = (width * height) / (analysisWidth * analysisHeight);
  const density = count / Math.max(1, width * height);
  return {
    confidence: Number(Math.min(0.95, areaRatio * 0.9 + density * 0.6).toFixed(3)),
    bounds: { x: minX, y: minY, width, height }
  };
}

function isCourtLikePixel(r: number, g: number, b: number): boolean {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const saturation = max === 0 ? 0 : (max - min) / max;
  const greenCourt = g > 55 && g > r * 1.08 && g > b * 0.72 && saturation > 0.18;
  const blueCourt = b > 55 && (b > r * 1.08 || g > r * 1.08) && saturation > 0.16;
  return greenCourt || blueCourt;
}

function scaleBounds(bounds: { x: number; y: number; width: number; height: number }, width: number, height: number) {
  return {
    x: Math.round((bounds.x / analysisWidth) * width),
    y: Math.round((bounds.y / analysisHeight) * height),
    width: Math.round((bounds.width / analysisWidth) * width),
    height: Math.round((bounds.height / analysisHeight) * height)
  };
}

function motionScores(frames: RGBFrame[]): number[] {
  return motionSamplesFromFrames(frames).map((sample) => sample.score);
}

function motionSamplesFromFrames(frames: RGBFrame[]): MotionSample[] {
  const samples: MotionSample[] = [];
  for (let index = 1; index < frames.length; index += 1) {
    const previous = frames[index - 1]!.data;
    const current = frames[index]!.data;
    let total = 0;
    for (let offset = 0; offset < current.length; offset += 12) {
      total += Math.abs((current[offset] ?? 0) - (previous[offset] ?? 0));
    }
    const startSeconds = frames[index - 1]!.timestamp;
    const endSeconds = frames[index]!.timestamp;
    samples.push({
      startSeconds: Number(startSeconds.toFixed(2)),
      endSeconds: Number(endSeconds.toFixed(2)),
      midpointSeconds: Number(((startSeconds + endSeconds) / 2).toFixed(2)),
      score: Number((total / (current.length / 12) / 255).toFixed(4))
    });
  }
  return samples;
}

function topMotionPeaks(samples: MotionSample[], limit: number): MotionSample[] {
  return [...samples]
    .sort((a, b) => b.score - a.score)
    .slice(0, limit)
    .map((sample) => ({
      ...sample,
      score: Number(sample.score.toFixed(4))
    }));
}

function generatedVideoTags(
  durationSeconds: number,
  averageMotion: number,
  peakMotion: number,
  semanticRecognitions?: LocalSemanticRecognitions
): string[] {
  const tags = ["AI视频理解"];
  if (durationSeconds >= 10 && averageMotion >= 0.035) tags.push("长回合候选");
  if (peakMotion >= 0.18) tags.push("高运动峰值");
  if (averageMotion >= 0.08) tags.push("节奏变化明显");
  if (semanticRecognitions?.smash.status === "candidate") tags.push("杀球候选");
  if (semanticRecognitions?.defensiveCounter.status === "candidate") tags.push("防守反击候选");
  if (semanticRecognitions?.celebration.status === "candidate") tags.push("庆祝候选");
  return tags;
}

function localSemanticRecognitions(
  metadata: VideoMetadata,
  motionSamples: MotionSample[],
  averageMotion: number,
  peakMotion: number
): LocalSemanticRecognitions {
  const orderedPeaks = topMotionPeaks(motionSamples, 3);
  const bestPeak = orderedPeaks[0];
  const dynamicThreshold = Math.max(0.035, averageMotion * 1.25);
  const highSamples = motionSamples.filter((sample) => sample.score >= dynamicThreshold);
  const highSampleSpan = highSamples.length >= 2
    ? highSamples[highSamples.length - 1]!.midpointSeconds - highSamples[0]!.midpointSeconds
    : 0;
  const tailSamples = motionSamples.filter((sample) => sample.midpointSeconds >= metadata.durationSeconds * 0.68);
  const tailAverage = average(tailSamples.map((sample) => sample.score));
  const peakContrast = averageMotion > 0 ? peakMotion / averageMotion : 0;

  const smashCandidate = Boolean(bestPeak && peakMotion >= dynamicThreshold && peakContrast >= 1.15);
  const defensiveCounterCandidate = highSamples.length >= 2 && highSampleSpan >= 0.6 && peakMotion >= dynamicThreshold;
  const celebrationCandidate = Boolean(
    bestPeak
      && peakMotion >= dynamicThreshold
      && bestPeak.midpointSeconds <= metadata.durationSeconds * 0.72
      && tailSamples.length > 0
      && tailAverage <= Math.max(0.015, averageMotion * 0.65)
  );

  return {
    smash: smashCandidate
      ? candidateRecognition(
        Math.min(0.86, 0.38 + peakMotion * 2.4 + Math.min(0.14, peakContrast * 0.02)),
        `最高帧差峰值出现在 ${bestPeak!.midpointSeconds}s，峰值 ${peakMotion.toFixed(4)}，明显高于平均 ${averageMotion.toFixed(4)}。`
      )
      : notDetectedRecognition(`最高帧差峰值 ${peakMotion.toFixed(4)} 未显著高于平均运动 ${averageMotion.toFixed(4)}，不标记杀球候选。`),
    defensiveCounter: defensiveCounterCandidate
      ? candidateRecognition(
        Math.min(0.82, 0.34 + highSamples.length * 0.08 + Math.min(0.16, highSampleSpan * 0.02)),
        `检测到 ${highSamples.length} 个连续高运动样本，跨度 ${highSampleSpan.toFixed(1)}s，符合防守后转换反击的候选节奏。`
      )
      : notDetectedRecognition(`高运动样本数量 ${highSamples.length}、跨度 ${highSampleSpan.toFixed(1)}s，不足以标记防守反击候选。`),
    celebration: celebrationCandidate
      ? candidateRecognition(
        Math.min(0.78, 0.32 + (peakMotion - tailAverage) * 2.2),
        `高运动峰值后尾段运动回落到 ${tailAverage.toFixed(4)}，画面进入相对静止，标记为得分庆祝候选。`
      )
      : notDetectedRecognition(`尾段平均运动 ${tailAverage.toFixed(4)} 未形成明显回落或峰值靠近片尾，不标记得分庆祝候选。`)
  };
}

function candidateRecognition(confidence: number, evidence: string): LocalRecognitionState {
  return {
    status: "candidate",
    confidence: Number(confidence.toFixed(3)),
    evidence
  };
}

function notDetectedRecognition(evidence: string): LocalRecognitionState {
  return {
    status: "not_detected",
    confidence: 0,
    evidence
  };
}

function buildEventCandidates(input: {
  metadata: VideoMetadata;
  motionPeaks: MotionSample[];
  averageMotion: number;
  peakMotion: number;
  highlightSegment: ReturnType<KwilsDatabase["createVideoSegment"]>;
  isLongRallyCandidate: boolean;
  semanticRecognitions: LocalSemanticRecognitions;
}) {
  const candidates = [
    {
      type: "highlight_candidate",
      title: "精彩片段候选",
      startSeconds: input.highlightSegment.startSeconds,
      durationSeconds: input.highlightSegment.durationSeconds,
      confidence: input.highlightSegment.confidence ?? 0,
      evidence: `围绕最高运动峰值生成，峰值强度 ${input.peakMotion.toFixed(4)}。`,
      requiresVisionModel: false
    }
  ];
  if (input.isLongRallyCandidate) {
    candidates.unshift({
      type: "long_rally_candidate",
      title: "长回合候选",
      startSeconds: 0,
      durationSeconds: Number(input.metadata.durationSeconds.toFixed(2)),
      confidence: Math.min(0.86, 0.42 + input.averageMotion * 2.2),
      evidence: `视频时长 ${input.metadata.durationSeconds.toFixed(1)} 秒，平均运动强度 ${input.averageMotion.toFixed(4)}。`,
      requiresVisionModel: false
    });
  }
  const topPeak = input.motionPeaks[0];
  if (topPeak && input.semanticRecognitions.smash.status === "candidate") {
    candidates.push({
      type: "smash_candidate",
      title: "杀球候选",
      startSeconds: Math.max(0, Number((topPeak.midpointSeconds - 0.8).toFixed(2))),
      durationSeconds: 2,
      confidence: input.semanticRecognitions.smash.confidence,
      evidence: input.semanticRecognitions.smash.evidence,
      requiresVisionModel: false
    });
  }
  if (topPeak && input.semanticRecognitions.defensiveCounter.status === "candidate") {
    candidates.push({
      type: "defensive_counter_candidate",
      title: "防守反击候选",
      startSeconds: Math.max(0, Number((topPeak.midpointSeconds - 1.5).toFixed(2))),
      durationSeconds: Math.min(6, Number(input.metadata.durationSeconds.toFixed(2))),
      confidence: input.semanticRecognitions.defensiveCounter.confidence,
      evidence: input.semanticRecognitions.defensiveCounter.evidence,
      requiresVisionModel: false
    });
  }
  if (topPeak && input.semanticRecognitions.celebration.status === "candidate") {
    const startSeconds = Math.min(
      Math.max(0, Number((topPeak.midpointSeconds + 0.8).toFixed(2))),
      Math.max(0, Number((input.metadata.durationSeconds - 2).toFixed(2)))
    );
    candidates.push({
      type: "celebration_candidate",
      title: "得分庆祝候选",
      startSeconds,
      durationSeconds: Math.min(3, Number((input.metadata.durationSeconds - startSeconds).toFixed(2))),
      confidence: input.semanticRecognitions.celebration.confidence,
      evidence: input.semanticRecognitions.celebration.evidence,
      requiresVisionModel: false
    });
  }
  input.motionPeaks.forEach((peak, index) => {
    candidates.push({
      type: "motion_peak_candidate",
      title: `运动峰值 ${index + 1}`,
      startSeconds: Math.max(0, Number((peak.midpointSeconds - 1.5).toFixed(2))),
      durationSeconds: 3,
      confidence: Math.min(0.9, 0.25 + peak.score * 2.1),
      evidence: `${peak.startSeconds}s-${peak.endSeconds}s 的帧差强度为 ${peak.score}。`,
      requiresVisionModel: false
    });
  });
  return candidates;
}

function buildVideoSummary(
  metadata: VideoMetadata,
  averageMotion: number,
  peakMotion: number,
  eventCandidates: Array<{ title: string; startSeconds: number; confidence: number }>
): string {
  const best = eventCandidates.sort((a, b) => b.confidence - a.confidence)[0];
  const bestText = best ? `重点候选出现在 ${best.startSeconds.toFixed(1)} 秒附近：${best.title}。` : "暂未形成稳定候选片段。";
  return `已抽帧分析 ${metadata.durationSeconds.toFixed(1)} 秒视频，平均运动强度 ${averageMotion.toFixed(4)}，峰值 ${peakMotion.toFixed(4)}。${bestText}`;
}

async function chooseHighlightStart(videoPath: string, metadata: VideoMetadata, duration: number, signal?: AbortSignal): Promise<number> {
  if (metadata.durationSeconds <= duration) {
    return 0;
  }
  try {
    const frames = await sampleFrames(videoPath, metadata.durationSeconds, 12, signal);
    const peak = topMotionPeaks(motionSamplesFromFrames(frames), 1)[0];
    if (!peak) {
      return boundedClipStart((metadata.durationSeconds - duration) / 2, metadata.durationSeconds, duration);
    }
    return boundedClipStart(peak.midpointSeconds - duration / 2, metadata.durationSeconds, duration);
  } catch {
    return boundedClipStart((metadata.durationSeconds - duration) / 2, metadata.durationSeconds, duration);
  }
}

function boundedClipStart(start: number, sourceDuration: number, clipDuration: number): number {
  return Number(Math.min(Math.max(0, start), Math.max(0, sourceDuration - clipDuration)).toFixed(2));
}

function average(values: number[]): number {
  return values.length ? Number((values.reduce((sum, value) => sum + value, 0) / values.length).toFixed(4)) : 0;
}

function panAdvice(dx: number, width: number): "left" | "right" | "hold" {
  if (dx > width * 0.08) return "right";
  if (dx < -width * 0.08) return "left";
  return "hold";
}

function tiltAdvice(dy: number, height: number): "up" | "down" | "hold" {
  if (dy > height * 0.08) return "down";
  if (dy < -height * 0.08) return "up";
  return "hold";
}

function framingSuggestions(
  bounds: { x: number; y: number; width: number; height: number } | null,
  pan: string,
  tilt: string,
  coverage: number
): string[] {
  if (!bounds) {
    return ["没有稳定检测到球场区域，建议重新选择更清晰的录像或保持固定机位。"];
  }
  const suggestions = ["保持手机稳定，尽量让底线和边线同时入画。"];
  if (pan !== "hold") suggestions.push(`建议云台 pan 向${pan === "left" ? "左" : "右"}微调。`);
  if (tilt !== "hold") suggestions.push(`建议云台 tilt 向${tilt === "up" ? "上" : "下"}微调。`);
  if (coverage < 0.25) suggestions.push("球场区域占画面偏小，建议靠近或使用更广角的固定机位。");
  return suggestions;
}

function pickClipDuration(durationSeconds: number, targetDurationSeconds?: 15 | 30 | 60): number {
  if (targetDurationSeconds) {
    return Math.max(1, Math.min(targetDurationSeconds, Number(durationSeconds.toFixed(2))));
  }
  if (durationSeconds >= 60) return 60;
  if (durationSeconds >= 30) return 30;
  if (durationSeconds >= 15) return 15;
  return Math.max(1, Number(durationSeconds.toFixed(2)));
}

function autoEditArgs(input: {
  inputPath: string;
  outputPath: string;
  overlayPath?: string;
  start: number;
  duration: number;
  filter: string;
  mode: "clip" | "cover";
}): string[] {
  if (input.mode === "cover") {
    if (input.overlayPath) {
      return [
        "-y",
        "-ss", String(input.start),
        "-i", input.inputPath,
        "-i", input.overlayPath,
        "-frames:v", "1",
        "-filter_complex", `[0:v]${input.filter}[base];[base][1:v]overlay=0:H-h:format=auto[v]`,
        "-map", "[v]",
        "-q:v", "3",
        input.outputPath
      ];
    }
    return [
      "-y",
      "-ss", String(input.start),
      "-i", input.inputPath,
      "-frames:v", "1",
      "-vf", input.filter,
      "-q:v", "3",
      input.outputPath
    ];
  }

  if (input.overlayPath) {
    return [
      "-y",
      "-ss", String(input.start),
      "-i", input.inputPath,
      "-loop", "1",
      "-i", input.overlayPath,
      "-t", String(input.duration),
      "-map", "0:a?",
      "-filter_complex", `[0:v]${input.filter}[base];[base][1:v]overlay=0:H-h:format=auto[v]`,
      "-map", "[v]",
      "-c:v", "libx264",
      "-preset", "veryfast",
      "-crf", "23",
      "-c:a", "aac",
      "-movflags", "+faststart",
      input.outputPath
    ];
  }

  return [
    "-y",
    "-ss", String(input.start),
    "-i", input.inputPath,
    "-t", String(input.duration),
    "-map", "0:v:0",
    "-map", "0:a?",
    "-vf", input.filter,
    "-c:v", "libx264",
    "-preset", "veryfast",
    "-crf", "23",
    "-c:a", "aac",
    "-movflags", "+faststart",
    input.outputPath
  ];
}

async function createTitleOverlay(title: string, outputPath: string): Promise<boolean> {
  const svg = `
    <svg width="1080" height="150" viewBox="0 0 1080 150" xmlns="http://www.w3.org/2000/svg">
      <rect width="1080" height="150" fill="rgba(0,0,0,0.42)"/>
      <text x="42" y="66" font-family="Arial Unicode MS, STHeiti, sans-serif" font-size="44" font-weight="700" fill="white">${escapeXML(title)}</text>
      <text x="42" y="112" font-family="Arial, sans-serif" font-size="24" font-weight="700" fill="rgba(255,255,255,0.82)" letter-spacing="2">KWILS AI HIGHLIGHT</text>
    </svg>
  `;
  try {
    await sharp(Buffer.from(svg)).png().toFile(outputPath);
    return fs.existsSync(outputPath);
  } catch {
    return false;
  }
}

function baseVideoFilter(): string {
  return [
    "scale='min(1080,iw)':-2",
    "eq=contrast=1.08:saturation=1.18:brightness=0.02",
    "unsharp=5:5:0.55:3:3:0.25"
  ].join(",");
}

function cleanOverlayTitle(value: string | null | undefined): string {
  return (value ?? "").replace(/\s+/g, " ").trim().slice(0, 40);
}

function escapeXML(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}
