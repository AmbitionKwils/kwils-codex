// Kwils 后台媒体控制台 —— 类型(镜像 iOS 端 Canonical 媒体域)。
// 当前 mock 数据源(见 store.ts),结构与 App 端一致,后续可替换为真实后端 / App 同步。

export type AIJobState =
  | "queued" | "uploading_inputs" | "processing"
  | "waiting_model" | "waiting_retry" | "completed" | "failed" | "cancelled";

export type UploadState = "pending" | "hashing" | "uploading" | "paused" | "completed" | "failed" | "cancelled";
export type ExportState = "queued" | "rendering" | "writing" | "completed" | "failed" | "cancelled";
export type RecordingCaptureMode = "record" | "highlight" | "training" | "match" | "live";

export interface MediaRecording {
  id: string;
  userId: string;
  userNickname: string;
  title: string;
  courtName: string;
  durationSeconds: number;
  resolution: string;
  frameRate: number | null;
  sessionState: string;
  cameraSlotIds: string[];
  activeSlotId: string | null;
  captureMode: RecordingCaptureMode | null;
  failureReason: string | null;
  remoteVideoId: string | null; // 云端视频 id;真机上传后台可见性(Field QA「上传可见」)的判断依据
  createdAt: string;
  state: string; // 会话状态机末态
}

export interface MediaAsset {
  id: string;
  title: string;
  courtName: string;
  ownerNickname: string;
  durationSeconds: number;
  resolution: string | null;
  frameRate: number | null;
  sessionState: string | null;
  cameraSlotIds: string[];
  activeSlotId: string | null;
  captureMode: RecordingCaptureMode | null;
  failureReason: string | null;
  byteSize: number;
  uploadState: UploadState;
  aiState: AIJobState | null;
  highlightCount: number;
  derivedCount: number; // 封面/缩略图/HLS/导出
  remoteVideoId: string | null; // 云端视频 id;真机上传后台可见性(Field QA「上传可见」)的判断依据
  createdAt: string;
}

export interface MediaAIJob {
  id: string;
  type: string;
  typeLabel: string;
  assetTitle: string;
  ownerNickname: string;
  providerId: string;
  modelName: string;
  executedLocally: boolean;
  state: AIJobState;
  progress: number;
  costEstimate: number;
  retryCount: number;
  error: string | null;
  createdAt: string;
}

export interface MediaExportTask {
  id: string;
  timelineName: string;
  ownerNickname: string;
  preset: string;
  aspectRatio: string;
  state: ExportState;
  progress: number;
  outputSizeBytes: number | null;
  error: string | null;
  createdAt: string;
}

export interface MediaProvider {
  providerId: string;
  providerName: string;
  baseUrl: string;
  defaultModel: string;
  isLocalRuntime: boolean;
  supportsVision: boolean;
  supportsVideo: boolean;
  enabled: boolean;
  fallbackProviderId: string | null;
  apiKeyMasked: string | null;
}

export interface MediaModel {
  modelName: string;
  providerId: string;
  displayName: string;
  version: string;
  supportsVision: boolean;
  supportsVideo: boolean;
  enabled: boolean;
}

export interface MediaAudit {
  id: string;
  at: string;
  actor: string;
  action: string;
  subjectType: string;
  subjectId: string;
  detail: string;
}

export interface MediaDashboard {
  totalAssets: number;
  totalDurationHours: number;
  activeUploads: number;
  activeAIJobs: number;
  failedJobs: number;
  storageBytes: number;
  estimatedAICost: number;
  last7dRecordings: number[];
}
