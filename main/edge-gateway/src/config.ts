import { createHash, randomInt } from "node:crypto";
import { chmod, mkdir, readFile, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";

export interface GatewayConfig {
  host: string;
  publicHost: string;
  port: number;
  gatewayID: string;
  name: string;
  pairingRequired: boolean;
  pairingCode: string;
  pairingCodePath: string;
  sampleVideoPath: string;
  recordingsDirectory: string;
}

export async function loadConfig(root = process.cwd()): Promise<GatewayConfig> {
  const runtimeDirectory = path.resolve(root, process.env.KWILS_GATEWAY_RUNTIME_DIR ?? "var");
  await mkdir(runtimeDirectory, { recursive: true });
  const pairingCodePath = path.join(runtimeDirectory, "pairing-code.txt");
  const pairingCode = process.env.KWILS_GATEWAY_PAIRING_CODE ?? await loadOrCreatePairingCode(pairingCodePath);
  const hostname = os.hostname();
  return {
    host: process.env.KWILS_GATEWAY_HOST ?? "0.0.0.0",
    publicHost: process.env.KWILS_GATEWAY_PUBLIC_HOST ?? firstLANAddress(),
    port: numberEnv("KWILS_GATEWAY_PORT", 9480),
    gatewayID: process.env.KWILS_GATEWAY_ID ?? `kwils-${createHash("sha256").update(hostname).digest("hex").slice(0, 12)}`,
    name: process.env.KWILS_GATEWAY_NAME ?? "Kwils 模拟参考网关",
    pairingRequired: process.env.KWILS_GATEWAY_PAIRING_REQUIRED !== "false",
    pairingCode,
    pairingCodePath,
    sampleVideoPath: path.resolve(root, process.env.KWILS_GATEWAY_SAMPLE_VIDEO ?? "var/sample.mp4"),
    recordingsDirectory: path.resolve(root, process.env.KWILS_GATEWAY_RECORDINGS_DIR ?? "var/recordings"),
  };
}

function firstLANAddress(): string {
  for (const entries of Object.values(os.networkInterfaces())) {
    const address = entries?.find((item) => item.family === "IPv4" && !item.internal);
    if (address) return address.address;
  }
  return "127.0.0.1";
}

async function loadOrCreatePairingCode(filePath: string): Promise<string> {
  try {
    return (await readFile(filePath, "utf8")).trim();
  } catch {
    const value = String(randomInt(0, 1_000_000)).padStart(6, "0");
    await writeFile(filePath, `${value}\n`, { mode: 0o600 });
    await chmod(filePath, 0o600);
    return value;
  }
}

function numberEnv(name: string, fallback: number): number {
  const value = Number(process.env[name] ?? fallback);
  if (!Number.isInteger(value) || value < 1 || value > 65_535) throw new Error(`${name} must be a valid port`);
  return value;
}
