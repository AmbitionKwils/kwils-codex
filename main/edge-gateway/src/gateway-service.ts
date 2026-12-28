import { randomUUID } from "node:crypto";
import type {
  CameraAdapter,
  CaptureMode,
  FinalizedRecording,
  GatewayInfo,
  RecordingSessionResponse,
  RecordingState,
} from "./contracts.js";
import { deviceCapabilities, kwilsDeviceProtocolVersion, protocolVersion } from "./contracts.js";
import { GatewaySecurity } from "./security.js";

interface SessionRecord {
  id: string;
  cameraID: string;
  courtName: string;
  mode: CaptureMode;
  state: RecordingState;
  createdAt: number;
  startedAt?: number;
  activeSegmentStartedAt?: number;
  accumulatedMilliseconds: number;
  finalized?: FinalizedRecording;
  failure?: string;
}

export interface GatewayServiceOptions {
  gatewayID: string;
  name: string;
  pairingRequired: boolean;
  pairingCode: string;
  adapter: CameraAdapter;
  finalizationDelayMilliseconds?: number;
}

export class GatewayService {
  readonly security: GatewaySecurity;
  private readonly sessions = new Map<string, SessionRecord>();
  private origin = "http://127.0.0.1:9480";
  private readonly finalizationDelayMilliseconds: number;

  constructor(private readonly options: GatewayServiceOptions) {
    this.security = new GatewaySecurity(options.pairingCode);
    this.finalizationDelayMilliseconds = options.finalizationDelayMilliseconds ?? 250;
  }

  setOrigin(origin: string): void {
    this.origin = origin.replace(/\/$/, "");
  }

  info(): GatewayInfo {
    return {
      gateway_id: this.options.gatewayID,
      name: this.options.name,
      protocol_version: protocolVersion,
      handshake: {
        protocol_version: kwilsDeviceProtocolVersion,
        capabilities: deviceCapabilities,
        authentication: this.options.pairingRequired ? "required" : "not_required",
        phase: this.options.pairingRequired ? "capabilities_received" : "ready",
      },
      status: "ready",
      pairing_required: this.options.pairingRequired,
    };
  }

  issueToken(code: string): string | null {
    return this.security.issueToken(code);
  }

  async cameras() {
    return this.options.adapter.listCameras();
  }

  async preview(cameraID: string) {
    await this.options.adapter.previewFile(cameraID);
    const pathname = `/api/v1/files/preview/${encodeURIComponent(cameraID)}`;
    return {
      stream_url: this.signedURL(pathname, 5 * 60),
      transport: "edgeGateway",
      expires_at: new Date(Date.now() + 5 * 60 * 1000).toISOString(),
    };
  }

  async createSession(cameraID: string, courtName: string, mode: CaptureMode): Promise<RecordingSessionResponse> {
    const camera = (await this.options.adapter.listCameras()).find((item) => item.id === cameraID);
    if (!camera || camera.status !== "ready") throw new GatewayOperationError(404, "camera_not_ready");
    const record: SessionRecord = {
      id: randomUUID(), cameraID, courtName, mode, state: "created",
      createdAt: Date.now(), accumulatedMilliseconds: 0,
    };
    this.sessions.set(record.id, record);
    return this.response(record);
  }

  command(sessionID: string, command: "start" | "pause" | "resume" | "stop"): RecordingSessionResponse {
    const record = this.session(sessionID);
    const now = Date.now();
    if (command === "start" && record.state === "created") {
      record.state = "recording";
      record.startedAt = now;
      record.activeSegmentStartedAt = now;
    } else if (command === "pause" && record.state === "recording") {
      this.closeActiveSegment(record, now);
      record.state = "paused";
    } else if (command === "resume" && record.state === "paused") {
      record.state = "recording";
      record.activeSegmentStartedAt = now;
    } else if (command === "stop" && (record.state === "recording" || record.state === "paused")) {
      this.closeActiveSegment(record, now);
      record.state = "finalizing";
      setTimeout(() => void this.finalize(record), this.finalizationDelayMilliseconds).unref();
    } else {
      throw new GatewayOperationError(409, `invalid_transition:${record.state}:${command}`);
    }
    return this.response(record);
  }

  manifest(sessionID: string) {
    const record = this.session(sessionID);
    if (record.state === "failed") throw new GatewayOperationError(500, record.failure ?? "finalization_failed");
    const pathname = `/api/v1/files/recordings/${encodeURIComponent(record.id)}`;
    return {
      session_id: record.id,
      file_name: record.finalized?.fileName ?? `${record.id}.mp4`,
      file_url: this.signedURL(pathname, 15 * 60),
      mime_type: record.finalized?.mimeType ?? "video/mp4",
      byte_size: record.finalized?.byteSize ?? 0,
      duration_seconds: record.finalized?.durationSeconds ?? this.elapsedSeconds(record),
      checksum_sha256: record.finalized?.checksumSHA256 ?? null,
      finalized: record.state === "finalized" && Boolean(record.finalized),
    };
  }

  async previewFile(cameraID: string) {
    return this.options.adapter.previewFile(cameraID);
  }

  recordingFile(sessionID: string): FinalizedRecording {
    const record = this.session(sessionID);
    if (record.state !== "finalized" || !record.finalized) throw new GatewayOperationError(409, "recording_not_finalized");
    return record.finalized;
  }

  private async finalize(record: SessionRecord): Promise<void> {
    try {
      record.finalized = await this.options.adapter.finalizeRecording(record.id, record.cameraID);
      record.state = "finalized";
    } catch (error) {
      record.state = "failed";
      record.failure = error instanceof Error ? error.message : "finalization_failed";
    }
  }

  private session(sessionID: string): SessionRecord {
    const record = this.sessions.get(sessionID);
    if (!record) throw new GatewayOperationError(404, "session_not_found");
    return record;
  }

  private closeActiveSegment(record: SessionRecord, now: number): void {
    if (record.activeSegmentStartedAt) {
      record.accumulatedMilliseconds += now - record.activeSegmentStartedAt;
      record.activeSegmentStartedAt = undefined;
    }
  }

  private elapsedSeconds(record: SessionRecord): number {
    const active = record.activeSegmentStartedAt ? Date.now() - record.activeSegmentStartedAt : 0;
    return Math.max(0, Math.floor((record.accumulatedMilliseconds + active) / 1000));
  }

  private response(record: SessionRecord): RecordingSessionResponse {
    return {
      id: record.id,
      camera_id: record.cameraID,
      state: record.state,
      started_at: record.startedAt ? new Date(record.startedAt).toISOString() : null,
      elapsed_seconds: this.elapsedSeconds(record),
    };
  }

  private signedURL(pathname: string, lifetimeSeconds: number): string {
    const expires = Math.floor(Date.now() / 1000) + lifetimeSeconds;
    const signature = this.security.signPath(pathname, expires);
    return `${this.origin}${pathname}?expires=${expires}&signature=${encodeURIComponent(signature)}`;
  }
}

export class GatewayOperationError extends Error {
  constructor(readonly statusCode: number, message: string) {
    super(message);
  }
}
