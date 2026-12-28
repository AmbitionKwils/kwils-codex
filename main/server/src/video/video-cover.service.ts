import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import fs from "node:fs";
import { promisify } from "node:util";
import { LocalVideoStorage } from "../storage/local-video.storage.js";

const execFileAsync = promisify(execFile);

export type VideoCoverResult = {
  filename: string;
  mimeType: "image/jpeg";
};

export class VideoCoverService {
  constructor(private readonly storage: LocalVideoStorage) {}

  async generate(uploadedFilename: string): Promise<VideoCoverResult | undefined> {
    const outputFilename = `${randomUUID()}.jpg`;
    const inputPath = this.storage.uploadedPath(uploadedFilename);
    const outputPath = this.storage.coverPath(outputFilename);
    try {
      await execFileAsync("ffmpeg", [
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-ss",
        "0.2",
        "-i",
        inputPath,
        "-frames:v",
        "1",
        "-q:v",
        "3",
        outputPath
      ]);
    } catch {
      fs.rmSync(outputPath, { force: true });
      return undefined;
    }

    if (!fs.existsSync(outputPath)) {
      fs.rmSync(outputPath, { force: true });
      return undefined;
    }

    return { filename: outputFilename, mimeType: "image/jpeg" };
  }
}
