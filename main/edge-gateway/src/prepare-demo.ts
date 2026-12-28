import { spawnSync } from "node:child_process";
import { access, mkdir } from "node:fs/promises";
import path from "node:path";

const output = path.resolve(process.cwd(), process.env.KWILS_GATEWAY_SAMPLE_VIDEO ?? "var/sample.mp4");
try {
  await access(output);
  process.exit(0);
} catch {}

await mkdir(path.dirname(output), { recursive: true });
const result = spawnSync("ffmpeg", [
  "-hide_banner", "-loglevel", "error", "-y",
  "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30",
  "-f", "lavfi", "-i", "sine=frequency=880:sample_rate=48000",
  "-t", "6", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
  "-movflags", "+faststart", output,
], { stdio: "inherit" });
if (result.error?.message.includes("ENOENT")) {
  throw new Error("ffmpeg is required for the simulated gateway sample. Install ffmpeg or set KWILS_GATEWAY_SAMPLE_VIDEO.");
}
if (result.status !== 0) throw new Error("Failed to generate the simulated gateway sample video.");
