export interface KwilsDeviceProtocolVersion {
  major: number;
  minor: number;
}

export type DeviceCapability =
  | "record"
  | "preview"
  | "pause"
  | "clock_sync"
  | "multi_camera"
  | "remote_settings"
  | "health_telemetry";

export const kwilsDeviceProtocolVersion: KwilsDeviceProtocolVersion = { major: 1, minor: 0 };
export const protocolVersion = `${kwilsDeviceProtocolVersion.major}.${kwilsDeviceProtocolVersion.minor}`;
export const deviceCapabilities: DeviceCapability[] = ["record", "preview", "pause"];

export type GatewayStatus = "ready" | "busy" | "degraded" | "offline";
export type RecordingState = "created" | "recording" | "paused" | "finalizing" | "finalized" | "failed";
export type CaptureMode = "record" | "highlight" | "training" | "match" | "live";

export interface GatewayInfo {
  gateway_id: string;
  name: string;
  protocol_version: string;
  handshake: GatewayHandshake;
  status: GatewayStatus;
  pairing_required: boolean;
}

export interface GatewayHandshake {
  protocol_version: KwilsDeviceProtocolVersion;
  capabilities: DeviceCapability[];
  authentication: "required" | "not_required";
  phase: "capabilities_received" | "ready";
}

export interface GatewayCamera {
  id: string;
  name: string;
  model: string | null;
  resolution: string;
  frames_per_second: number;
  status: GatewayStatus;
}

export interface RecordingSessionResponse {
  id: string;
  camera_id: string;
  state: RecordingState;
  started_at: string | null;
  elapsed_seconds: number;
}

export interface FinalizedRecording {
  filePath: string;
  fileName: string;
  mimeType: string;
  byteSize: number;
  durationSeconds: number;
  checksumSHA256: string;
}

export interface CameraAdapter {
  listCameras(): Promise<GatewayCamera[]>;
  previewFile(cameraID: string): Promise<{ filePath: string; mimeType: string }>;
  finalizeRecording(sessionID: string, cameraID: string): Promise<FinalizedRecording>;
}
