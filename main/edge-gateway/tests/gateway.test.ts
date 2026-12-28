import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { after, before, test } from "node:test";
import { discoveryTXT } from "../src/discovery.js";
import { GatewayService } from "../src/gateway-service.js";
import { createGatewayHTTPServer } from "../src/http-server.js";
import { SimulatedCameraAdapter } from "../src/simulated-camera.js";

let root = "";
let origin = "";
let server: http.Server;
let service: GatewayService;
let token = "";
const sample = Buffer.from("kwils-reference-video-bytes");

before(async () => {
  root = await mkdtemp(path.join(os.tmpdir(), "kwils-edge-gateway-"));
  const samplePath = path.join(root, "sample.mp4");
  await writeFile(samplePath, sample);
  service = new GatewayService({
    gatewayID: "gateway-test",
    name: "Kwils Test Gateway",
    pairingRequired: true,
    pairingCode: "123456",
    adapter: new SimulatedCameraAdapter(samplePath, path.join(root, "recordings")),
    finalizationDelayMilliseconds: 5,
  });
  server = createGatewayHTTPServer(service);
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  assert(address && typeof address !== "string");
  origin = `http://127.0.0.1:${address.port}`;
  service.setOrigin(origin);
});

after(async () => {
  await new Promise<void>((resolve) => server.close(() => resolve()));
  await rm(root, { recursive: true, force: true });
});

test("publishes the iOS Bonjour TXT contract", () => {
  assert.deepEqual(discoveryTXT(service, origin), {
    control_url: origin,
    protocol_version: "1.0",
    source_kind: "gateway",
    pairing_required: "true",
    capabilities: "record,preview,pause",
  });
});

test("requires the protocol header and pairing before camera access", async () => {
  const missingProtocol = await fetch(`${origin}/api/v1/gateway`);
  assert.equal(missingProtocol.status, 426);
  const info = await request("/api/v1/gateway");
  assert.equal(info.response.status, 200);
  assert.equal(info.body.protocol_version, "1.0");
  assert.deepEqual(info.body.handshake, {
    protocol_version: { major: 1, minor: 0 },
    capabilities: ["record", "preview", "pause"],
    authentication: "required",
    phase: "capabilities_received",
  });
  const cameras = await request("/api/v1/cameras");
  assert.equal(cameras.response.status, 428);
});

test("pairs once and authorizes control without echoing the pairing code", async () => {
  const rejected = await request("/api/v1/pairings", { method: "POST", body: { code: "000000", client_name: "Test" } });
  assert.equal(rejected.response.status, 403);
  const paired = await request("/api/v1/pairings", { method: "POST", body: { code: "123456", client_name: "Test" } });
  assert.equal(paired.response.status, 200);
  token = paired.body.access_token;
  assert.equal(typeof token, "string");
  assert(!JSON.stringify(paired.body).includes("123456"));
  const cameras = await request("/api/v1/cameras", { token });
  assert.equal(cameras.response.status, 200);
  assert.equal(cameras.body[0].id, "sim-court-01");
});

test("serves a signed preview URL with byte-range support", async () => {
  const preview = await request("/api/v1/cameras/sim-court-01/preview", { method: "POST", body: {}, token });
  assert.equal(preview.response.status, 200);
  assert.equal(preview.body.transport, "edgeGateway");
  const response = await fetch(preview.body.stream_url, { headers: { Range: "bytes=0-4" } });
  assert.equal(response.status, 206);
  assert.equal(Buffer.from(await response.arrayBuffer()).toString(), sample.subarray(0, 5).toString());
});

test("runs the recording lifecycle and returns a checksummed finalized file", async () => {
  const created = await request("/api/v1/recording-sessions", {
    method: "POST", token, body: { camera_id: "sim-court-01", court_name: "Court 01", mode: "training" },
  });
  assert.equal(created.response.status, 201);
  const id = created.body.id;
  assert.equal((await command(id, "start")).body.state, "recording");
  assert.equal((await command(id, "pause")).body.state, "paused");
  assert.equal((await command(id, "resume")).body.state, "recording");
  assert.equal((await command(id, "stop")).body.state, "finalizing");

  let manifest: any;
  for (let attempt = 0; attempt < 20; attempt += 1) {
    manifest = (await request(`/api/v1/recording-sessions/${id}/manifest`, { token })).body;
    if (manifest.finalized) break;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.equal(manifest.finalized, true);
  assert.equal(manifest.byte_size, sample.length);
  assert.equal(manifest.checksum_sha256, createHash("sha256").update(sample).digest("hex"));
  const response = await fetch(manifest.file_url);
  assert.equal(response.status, 200);
  assert.deepEqual(Buffer.from(await response.arrayBuffer()), sample);
});

async function command(id: string, value: string) {
  return request(`/api/v1/recording-sessions/${id}/${value}`, { method: "POST", body: {}, token });
}

async function request(
  pathname: string,
  options: { method?: string; body?: unknown; token?: string } = {},
): Promise<{ response: Response; body: any }> {
  const headers: Record<string, string> = { "X-Kwils-Protocol-Version": "1" };
  if (options.body !== undefined) headers["Content-Type"] = "application/json";
  if (options.token) headers.Authorization = `Bearer ${options.token}`;
  const response = await fetch(`${origin}${pathname}`, {
    method: options.method ?? "GET",
    headers,
    body: options.body === undefined ? undefined : JSON.stringify(options.body),
  });
  return { response, body: await response.json() };
}
