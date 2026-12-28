// Kwils 后台媒体控制台 —— mock 数据源(单进程内存)。
// 与 iOS 端 MediaStore 同语义;后续替换为真实后端 / App 同步时,只换这一层。

import type {
  MediaRecording, MediaAsset, MediaAIJob, MediaExportTask,
  MediaProvider, MediaModel, MediaAudit, MediaDashboard, RecordingCaptureMode,
} from "./types";

function iso(daysAgo: number, hoursAgo = 0): string {
  return new Date(Date.now() - daysAgo * 86_400_000 - hoursAgo * 3_600_000).toISOString();
}

export const mediaRecordings: MediaRecording[] = [
  { id: "rec-1001", userId: "u-1", userNickname: "林川", title: "周三双打训练回放", courtName: "青岛羽羽中心 · 3号场", durationSeconds: 426, resolution: "1080p", frameRate: 30, sessionState: "ai_ready", cameraSlotIds: ["wide"], activeSlotId: "wide", captureMode: "training", failureReason: null, remoteVideoId: "demo-remote-1001", createdAt: iso(1), state: "ai_ready" },
  { id: "rec-1002", userId: "u-2", userNickname: "阿伟", title: "反手接杀专项", courtName: "市北运动公园 · 2号场", durationSeconds: 318, resolution: "2160p", frameRate: 60, sessionState: "uploaded", cameraSlotIds: ["wide", "tele"], activeSlotId: "tele", captureMode: "match", failureReason: null, remoteVideoId: "demo-remote-1002", createdAt: iso(2), state: "uploaded" },
  { id: "rec-1003", userId: "u-3", userNickname: "Mia", title: "队内积分赛第二局", courtName: "青岛羽羽中心 · 1号场", durationSeconds: 612, resolution: "720p", frameRate: 30, sessionState: "local_saved", cameraSlotIds: ["front"], activeSlotId: "front", captureMode: "training", failureReason: null, remoteVideoId: null, createdAt: iso(3), state: "local_saved" },
];

export const mediaAssets: MediaAsset[] = [
  { id: "a-1", title: "周三双打训练回放", courtName: "青岛羽羽中心 · 3号场", ownerNickname: "林川", durationSeconds: 426, resolution: "1080p", frameRate: 30, sessionState: "ai_ready", cameraSlotIds: ["wide"], activeSlotId: "wide", captureMode: "training", failureReason: null, byteSize: 398_000_000, uploadState: "completed", aiState: "completed", highlightCount: 9, derivedCount: 3, remoteVideoId: "demo-remote-1001", createdAt: iso(1) },
  { id: "a-2", title: "反手接杀专项", courtName: "市北运动公园 · 2号场", ownerNickname: "阿伟", durationSeconds: 318, resolution: "2160p", frameRate: 60, sessionState: "uploaded", cameraSlotIds: ["wide", "tele"], activeSlotId: "tele", captureMode: "match", failureReason: null, byteSize: 262_000_000, uploadState: "uploading", aiState: "processing", highlightCount: 0, derivedCount: 1, remoteVideoId: null, createdAt: iso(2) },
  { id: "a-3", title: "队内积分赛第二局", courtName: "青岛羽羽中心 · 1号场", ownerNickname: "Mia", durationSeconds: 612, resolution: "720p", frameRate: 30, sessionState: "local_saved", cameraSlotIds: ["front"], activeSlotId: "front", captureMode: "training", failureReason: null, byteSize: 540_000_000, uploadState: "pending", aiState: null, highlightCount: 0, derivedCount: 0, remoteVideoId: null, createdAt: iso(3) },
];

export const mediaAIJobs: MediaAIJob[] = [
  { id: "job-1", type: "highlight_cloud", typeLabel: "高光提炼", assetTitle: "周三双打训练回放", ownerNickname: "林川", providerId: "deepseek", modelName: "deepseek-chat", executedLocally: false, state: "completed", progress: 1, costEstimate: 0.05, retryCount: 0, error: null, createdAt: iso(1) },
  { id: "job-2", type: "rally_segment", typeLabel: "回合切分", assetTitle: "反手接杀专项", ownerNickname: "阿伟", providerId: "deepseek", modelName: "deepseek-chat", executedLocally: false, state: "processing", progress: 0.55, costEstimate: 0.03, retryCount: 0, error: null, createdAt: iso(0, 1) },
  { id: "job-3", type: "court_detect", typeLabel: "球场识别", assetTitle: "队内积分赛第二局", ownerNickname: "Mia", providerId: "kwils-local", modelName: "vision-on-device", executedLocally: true, state: "completed", progress: 1, costEstimate: 0, retryCount: 0, error: null, createdAt: iso(0, 3) },
  { id: "job-4", type: "shuttle_track", typeLabel: "羽球追踪", assetTitle: "队内积分赛第二局", ownerNickname: "Mia", providerId: "deepseek", modelName: "deepseek-chat", executedLocally: false, state: "failed", progress: 0, costEstimate: 0, retryCount: 2, error: "云端视频 AI 需先把素材上传到云空间。", createdAt: iso(0, 4) },
];

export const mediaExports: MediaExportTask[] = [
  { id: "exp-1", timelineName: "周三双打训练 · 剪辑", ownerNickname: "林川", preset: "1080p · 30fps", aspectRatio: "16:9", state: "completed", progress: 1, outputSizeBytes: 84_000_000, error: null, createdAt: iso(1) },
  { id: "exp-2", timelineName: "积分赛高光 · 竖屏", ownerNickname: "Mia", preset: "竖屏 9:16", aspectRatio: "9:16", state: "rendering", progress: 0.4, outputSizeBytes: null, error: null, createdAt: iso(0, 1) },
];

export const mediaProviders: MediaProvider[] = [
  { providerId: "kwils-local", providerName: "Kwils 本地引擎", baseUrl: "device://vision", defaultModel: "vision-on-device", isLocalRuntime: true, supportsVision: true, supportsVideo: false, enabled: true, fallbackProviderId: null, apiKeyMasked: null },
  { providerId: "deepseek", providerName: "DeepSeek", baseUrl: "https://api.deepseek.com/v1", defaultModel: "deepseek-chat", isLocalRuntime: false, supportsVision: true, supportsVideo: true, enabled: true, fallbackProviderId: "kwils-local", apiKeyMasked: "sk-1***cdef" },
  { providerId: "ollama", providerName: "Ollama 本地", baseUrl: "http://127.0.0.1:11434", defaultModel: "qwen2.5-vl", isLocalRuntime: true, supportsVision: true, supportsVideo: false, enabled: false, fallbackProviderId: null, apiKeyMasked: null },
];

export const mediaModels: MediaModel[] = [
  { modelName: "vision-on-device", providerId: "kwils-local", displayName: "设备端视觉(Vision)", version: "ios-17", supportsVision: true, supportsVideo: false, enabled: true },
  { modelName: "deepseek-chat", providerId: "deepseek", displayName: "DeepSeek Chat", version: "v3", supportsVision: true, supportsVideo: true, enabled: true },
  { modelName: "qwen2.5-vl", providerId: "ollama", displayName: "Qwen2.5-VL", version: "7b", supportsVision: true, supportsVideo: false, enabled: false },
];

export const mediaAudits: MediaAudit[] = [
  { id: "au-1", at: iso(0, 1), actor: "ai:deepseek", action: "aijob.completed", subjectType: "AIJob", subjectId: "job-1", detail: "高光提炼 · 云端增强" },
  { id: "au-2", at: iso(0, 2), actor: "user", action: "upload.completed", subjectType: "UploadTask", subjectId: "up-1", detail: "周三双打训练回放" },
  { id: "au-3", at: iso(0, 4), actor: "system", action: "aijob.failed", subjectType: "AIJob", subjectId: "job-4", detail: "羽球追踪:需先上传" },
  { id: "au-4", at: iso(1), actor: "user", action: "session.transition", subjectType: "RecordingSession", subjectId: "rec-1001", detail: "finalizing → local_saved" },
];

export function mediaDashboard(): MediaDashboard {
  return {
    totalAssets: mediaAssets.length,
    totalDurationHours: Math.round((mediaAssets.reduce((s, a) => s + a.durationSeconds, 0) / 3600) * 10) / 10,
    activeUploads: mediaAssets.filter((a) => a.uploadState === "uploading" || a.uploadState === "pending").length,
    activeAIJobs: mediaAIJobs.filter((j) => !["completed", "failed", "cancelled"].includes(j.state)).length,
    failedJobs: mediaAIJobs.filter((j) => j.state === "failed").length + mediaExports.filter((e) => e.state === "failed").length,
    storageBytes: mediaAssets.reduce((s, a) => s + a.byteSize, 0),
    estimatedAICost: Math.round(mediaAIJobs.reduce((s, j) => s + j.costEstimate, 0) * 1000) / 1000,
    last7dRecordings: [2, 1, 3, 0, 2, 4, 1],
  };
}

export function failedJobs() {
  return mediaAIJobs.filter((j) => j.state === "failed");
}

export function bytesText(b: number | null): string {
  if (b == null) return "—";
  const mb = b / 1024 / 1024;
  return mb >= 1024 ? `${(mb / 1024).toFixed(1)} GB` : `${Math.round(mb)} MB`;
}

export function durationText(sec: number): string {
  const s = Math.max(0, Math.round(sec));
  return `${String(Math.floor(s / 60)).padStart(2, "0")}:${String(s % 60).padStart(2, "0")}`;
}

const CAPTURE_MODE_LABEL: Record<RecordingCaptureMode, string> = {
  record: "自由录制",
  highlight: "高光优先",
  training: "训练复盘",
  match: "正式比赛",
  live: "直播模式",
};

export function captureModeText(mode: RecordingCaptureMode | null): string {
  return mode ? CAPTURE_MODE_LABEL[mode] : "—";
}
