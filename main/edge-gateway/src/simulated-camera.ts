import { createHash } from "node:crypto";
import { createReadStream } from "node:fs";
import { copyFile, mkdir, stat } from "node:fs/promises";
import path from "node:path";
import type { CameraAdapter, FinalizedRecording, GatewayCamera } from "./contracts.js";

export class SimulatedCameraAdapter implements CameraAdapter {
  private readonly camera: GatewayCamera = {
    id: "sim-court-01",
    name: "模拟球场 01",
    model: "Kwils Reference Adapter",
    resolution: "1080p",
    frames_per_second: 30,
    status: "ready",
  };

  constructor(
    private readonly sampleVideoPath: string,
    private readonly recordingsDirectory: string,
  ) {}

  async listCameras(): Promise<GatewayCamera[]> {
    await stat(this.sampleVideoPath);
    return [this.camera];
  }

  async previewFile(cameraID: string): Promise<{ filePath: string; mimeType: string }> {
    this.assertCamera(cameraID);
    await stat(this.sampleVideoPath);
    return { filePath: this.sampleVideoPath, mimeType: "video/mp4" };
  }

  async finalizeRecording(sessionID: string, cameraID: string): Promise<FinalizedRecording> {
    this.assertCamera(cameraID);
    await mkdir(this.recordingsDirectory, { recursive: true });
    const fileName = `${sessionID}.mp4`;
    const filePath = path.join(this.recordingsDirectory, fileName);
    await copyFile(this.sampleVideoPath, filePath);
    const metadata = await stat(filePath);
    return {
      filePath,
      fileName,
      mimeType: "video/mp4",
      byteSize: metadata.size,
      durationSeconds: 6,
      checksumSHA256: await sha256(filePath),
    };
  }

  private assertCamera(cameraID: string): void {
    if (cameraID !== this.camera.id) throw new Error("camera_not_found");
  }
}

async function sha256(filePath: string): Promise<string> {
  const digest = createHash("sha256");
  for await (const chunk of createReadStream(filePath)) digest.update(chunk);
  return digest.digest("hex");
}
