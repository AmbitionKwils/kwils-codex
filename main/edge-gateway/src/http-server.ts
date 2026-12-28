import { createReadStream } from "node:fs";
import { stat } from "node:fs/promises";
import http, { type IncomingMessage, type ServerResponse } from "node:http";
import type { CaptureMode } from "./contracts.js";
import { protocolVersion } from "./contracts.js";
import { GatewayOperationError, GatewayService } from "./gateway-service.js";

const bodyLimit = 32 * 1024;
const captureModes = new Set<CaptureMode>(["record", "highlight", "training", "match", "live"]);

export function createGatewayHTTPServer(service: GatewayService): http.Server {
  return http.createServer(async (request, response) => {
    try {
      await route(service, request, response);
    } catch (error) {
      const status = error instanceof GatewayOperationError ? error.statusCode : 500;
      const message = error instanceof Error ? error.message : "gateway_error";
      sendJSON(response, status, { message });
    }
  });
}

async function route(service: GatewayService, request: IncomingMessage, response: ServerResponse): Promise<void> {
  const url = new URL(request.url ?? "/", "http://gateway.local");
  if (url.pathname === "/health" && request.method === "GET") {
    sendJSON(response, 200, { status: "ok", protocol_version: protocolVersion });
    return;
  }
  if (url.pathname.startsWith("/api/v1/files/")) {
    await serveFile(service, request, response, url);
    return;
  }
  if (!url.pathname.startsWith("/api/v1/")) throw new GatewayOperationError(404, "not_found");
  requireProtocol(request);

  if (url.pathname === "/api/v1/gateway" && request.method === "GET") {
    sendJSON(response, 200, service.info());
    return;
  }
  if (url.pathname === "/api/v1/pairings" && request.method === "POST") {
    const body = await readJSON(request);
    const code = stringField(body, "code");
    stringField(body, "client_name");
    const token = service.issueToken(code);
    if (!token) throw new GatewayOperationError(403, "pairing_code_rejected");
    sendJSON(response, 200, { gateway_id: service.info().gateway_id, access_token: token });
    return;
  }

  requireAuthorization(service, request);
  if (url.pathname === "/api/v1/cameras" && request.method === "GET") {
    sendJSON(response, 200, await service.cameras());
    return;
  }
  const previewMatch = url.pathname.match(/^\/api\/v1\/cameras\/([^/]+)\/preview$/);
  if (previewMatch && request.method === "POST") {
    sendJSON(response, 200, await service.preview(decodeURIComponent(previewMatch[1])));
    return;
  }
  if (url.pathname === "/api/v1/recording-sessions" && request.method === "POST") {
    const body = await readJSON(request);
    const mode = stringField(body, "mode") as CaptureMode;
    if (!captureModes.has(mode)) throw new GatewayOperationError(400, "invalid_capture_mode");
    sendJSON(response, 201, await service.createSession(
      stringField(body, "camera_id"), stringField(body, "court_name"), mode,
    ));
    return;
  }
  const commandMatch = url.pathname.match(/^\/api\/v1\/recording-sessions\/([^/]+)\/(start|pause|resume|stop)$/);
  if (commandMatch && request.method === "POST") {
    sendJSON(response, 200, service.command(decodeURIComponent(commandMatch[1]), commandMatch[2] as "start" | "pause" | "resume" | "stop"));
    return;
  }
  const manifestMatch = url.pathname.match(/^\/api\/v1\/recording-sessions\/([^/]+)\/manifest$/);
  if (manifestMatch && request.method === "GET") {
    sendJSON(response, 200, service.manifest(decodeURIComponent(manifestMatch[1])));
    return;
  }
  throw new GatewayOperationError(404, "not_found");
}

function requireProtocol(request: IncomingMessage): void {
  const major = request.headers["x-kwils-protocol-version"]?.toString().split(".")[0];
  if (major !== "1") throw new GatewayOperationError(426, "unsupported_protocol_version");
}

function requireAuthorization(service: GatewayService, request: IncomingMessage): void {
  if (!service.info().pairing_required) return;
  if (!request.headers.authorization) throw new GatewayOperationError(428, "pairing_required");
  if (!service.security.isAuthorized(request.headers.authorization)) throw new GatewayOperationError(401, "unauthorized");
}

async function readJSON(request: IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const value = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
    size += value.length;
    if (size > bodyLimit) throw new GatewayOperationError(413, "request_body_too_large");
    chunks.push(value);
  }
  try {
    const value: unknown = JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}");
    if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error();
    return value as Record<string, unknown>;
  } catch {
    throw new GatewayOperationError(400, "invalid_json");
  }
}

function stringField(body: Record<string, unknown>, key: string): string {
  const value = body[key];
  if (typeof value !== "string" || !value.trim()) throw new GatewayOperationError(400, `invalid_${key}`);
  return value.trim();
}

async function serveFile(
  service: GatewayService,
  request: IncomingMessage,
  response: ServerResponse,
  url: URL,
): Promise<void> {
  if (request.method !== "GET") throw new GatewayOperationError(405, "method_not_allowed");
  const authorized = service.security.isAuthorized(request.headers.authorization);
  const signed = service.security.verifyPath(url.pathname, url.searchParams.get("expires"), url.searchParams.get("signature"));
  if (!authorized && !signed) throw new GatewayOperationError(401, "invalid_or_expired_file_access");

  const preview = url.pathname.match(/^\/api\/v1\/files\/preview\/([^/]+)$/);
  const recording = url.pathname.match(/^\/api\/v1\/files\/recordings\/([^/]+)$/);
  const file = preview
    ? await service.previewFile(decodeURIComponent(preview[1]))
    : recording
      ? service.recordingFile(decodeURIComponent(recording[1]))
      : null;
  if (!file) throw new GatewayOperationError(404, "file_not_found");
  await streamFile(request, response, file.filePath, file.mimeType);
}

async function streamFile(request: IncomingMessage, response: ServerResponse, filePath: string, mimeType: string): Promise<void> {
  const metadata = await stat(filePath);
  response.setHeader("Accept-Ranges", "bytes");
  response.setHeader("Cache-Control", "private, no-store");
  response.setHeader("Content-Type", mimeType);
  const range = request.headers.range?.match(/^bytes=(\d*)-(\d*)$/);
  if (!range) {
    response.writeHead(200, { "Content-Length": metadata.size });
    createReadStream(filePath).pipe(response);
    return;
  }
  const start = range[1] ? Number(range[1]) : 0;
  const end = range[2] ? Number(range[2]) : metadata.size - 1;
  if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start < 0 || end < start || end >= metadata.size) {
    response.writeHead(416, { "Content-Range": `bytes */${metadata.size}` });
    response.end();
    return;
  }
  response.writeHead(206, {
    "Content-Length": end - start + 1,
    "Content-Range": `bytes ${start}-${end}/${metadata.size}`,
  });
  createReadStream(filePath, { start, end }).pipe(response);
}

function sendJSON(response: ServerResponse, status: number, body: unknown): void {
  if (response.headersSent) return;
  const data = Buffer.from(JSON.stringify(body));
  response.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": data.length,
    "Cache-Control": "no-store",
  });
  response.end(data);
}
