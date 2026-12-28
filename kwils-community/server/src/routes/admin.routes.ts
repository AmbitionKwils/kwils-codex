import { Router, type NextFunction, type Request, type Response } from "express";
import { timingSafeEqual } from "node:crypto";
import { z, type ZodSchema } from "zod";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { redactReleaseSecrets } from "./media-sync.routes.js";

type AsyncRoute = (req: Request, res: Response) => Promise<void>;

const patchSchema = z.object({
  patch: z.record(z.unknown()).default({})
});

const providerIdSchema = z.string().trim().min(1).max(80).regex(/^[a-z0-9._:-]+$/i, "providerId 只能包含字母、数字、点、下划线、冒号或连字符。");
const aiProviderCreateSchema = z.object({
  providerId: providerIdSchema,
  providerName: z.string().trim().min(1).max(120),
  type: z.string().trim().min(1).max(60),
  baseUrl: z.string().trim().max(300).default(""),
  apiKey: z.string().max(4000).optional(),
  defaultModel: z.string().trim().max(120).default(""),
  fallbackModel: z.string().trim().max(120).default(""),
  fallbackPriority: z.number().int().min(0).max(10000).default(100),
  availableModels: z.array(z.string().trim().min(1).max(120)).default([]),
  temperature: z.number().min(0).max(2).default(0.2),
  maxTokens: z.number().int().min(1).max(200000).default(4096),
  supportsToolCalling: z.boolean().default(false),
  supportsVision: z.boolean().default(false),
  supportsFileUpload: z.boolean().default(false),
  supportsJsonMode: z.boolean().default(false),
  enabled: z.boolean().default(true),
  isDefault: z.boolean().default(false)
});
const aiProviderPatchSchema = aiProviderCreateSchema.omit({ providerId: true }).partial();
const aiProviderTestSchema = z.object({
  providerId: providerIdSchema
});
const aiGatewayChatSchema = z.object({
  providerId: providerIdSchema.optional(),
  modelName: z.string().trim().max(120).optional(),
  systemPrompt: z.string().trim().min(1).max(8000),
  userPrompt: z.string().trim().min(1).max(12000),
  responseFormat: z.enum(["json_object"]).optional(),
  fallbackMode: z.enum(["auto", "off"]).default("auto"),
  temperature: z.number().min(0).max(2).optional(),
  maxTokens: z.number().int().min(1).max(200000).optional()
});

// Release Check 单项更新:状态枚举 + 必填 updatedBy;evidence/notes 入库前再脱敏。
const RELEASE_CHECK_STATUSES = ["通过", "P1 跟进", "P0 阻塞", "范围排除", "待办"] as const;
const releaseCheckPatchSchema = z.object({
  status: z.enum(RELEASE_CHECK_STATUSES),
  severity: z.string().max(40).optional(),
  owner: z.string().max(120).optional(),
  evidence: z.string().max(4000).optional(),
  notes: z.string().max(4000).optional(),
  updatedBy: z.string().trim().min(1, "updatedBy 必填").max(120),
});

export function createAdminRouter(database: KwilsDatabase): Router {
  const router = Router();

  router.get("/admin/resources/:slug", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const resource = database.adminListResource(routeSlug(req));
    if (!resource) {
      throw new AppError(404, "ADMIN_RESOURCE_NOT_FOUND", "这个后台资源不存在。");
    }
    sendSuccess(res, resource);
  }));

  router.patch("/admin/resources/:slug/:id", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const body = parseRequest(patchSchema, req.body);
    const row = database.adminPatchResource(routeSlug(req), routeID(req), body.patch ?? {});
    if (!row) {
      throw new AppError(404, "ADMIN_RESOURCE_ROW_NOT_FOUND", "找不到这条后台记录。");
    }
    sendSuccess(res, { row });
  }));

  // ── AI Provider 配置:真实元数据持久化 + 元数据审计,不保存明文 API Key ───────
  router.get("/admin/ai-providers", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    sendSuccess(res, { providers: database.listAIProviders() });
  }));

  router.post("/admin/ai-providers", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const input = parseRequest(aiProviderCreateSchema, req.body);
    if (database.getAIProvider(input.providerId)) {
      throw new AppError(409, "AI_PROVIDER_EXISTS", "这个 AI Provider 已存在。");
    }
    const provider = database.createAIProvider({ ...input, custom: true }, adminActor(req));
    sendSuccess(res, { provider }, 201);
  }));

  router.patch("/admin/ai-providers/:id", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const input = parseRequest(aiProviderPatchSchema, req.body);
    const provider = database.patchAIProvider(routeID(req), input, adminActor(req));
    if (!provider) {
      throw new AppError(404, "AI_PROVIDER_NOT_FOUND", "找不到这个 AI Provider。");
    }
    sendSuccess(res, { provider });
  }));

  router.delete("/admin/ai-providers/:id", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const result = database.deleteAIProvider(routeID(req), adminActor(req));
    if (result === "not_found") {
      throw new AppError(404, "AI_PROVIDER_NOT_FOUND", "找不到这个 AI Provider。");
    }
    if (result === "protected") {
      throw new AppError(400, "AI_PROVIDER_PROTECTED", "内置 AI Provider 不能删除，只能禁用。");
    }
    sendSuccess(res, { deleted: true });
  }));

  router.get("/admin/ai-providers/audit", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    sendSuccess(res, { logs: database.listAIProviderAuditLogs() });
  }));

  router.post("/admin/ai-providers/test", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const input = parseRequest(aiProviderTestSchema, req.body);
    const provider = database.getAIProvider(input.providerId);
    if (!provider) {
      throw new AppError(404, "AI_PROVIDER_NOT_FOUND", "找不到这个 AI Provider。");
    }
    const secret = database.getAIProviderSecret(provider.providerId);
    if (secret) {
      const result = await testAIProviderConnection(provider, secret);
      database.recordAIProviderConnectionTest(provider, {
        actor: adminActor(req),
        result: result.ok ? "success" : "failed",
        detail: result.ok ? "local encrypted secret connection test passed" : result.message,
        status: result.status,
        latencyMs: result.latencyMs,
        modelCount: result.models.length,
        message: result.message
      });
      sendSuccess(res, result);
      return;
    }
    const pending = {
      ok: false,
      status: provider.apiKeyConfigured ? "kms_not_connected" : "missing_api_key",
      providerId: provider.providerId,
      message: provider.apiKeyConfigured
        ? "API Key 目前只保存为脱敏元数据和 kms-pending 引用；接入 KMS/Secret Manager 后才能真实测试连接。"
        : "这个 Provider 还没有配置 API Key。"
    };
    database.recordAIProviderConnectionTest(provider, {
      actor: adminActor(req),
      result: "blocked",
      detail: pending.message,
      status: pending.status,
      latencyMs: null,
      modelCount: 0,
      message: pending.message
    });
    sendSuccess(res, pending);
  }));

  router.post("/admin/ai-gateway/chat-completions", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const input = parseRequest(aiGatewayChatSchema, req.body);
    const gatewayInput = { ...input, fallbackMode: input.fallbackMode ?? "auto" };
    const providers = database.listAIProviders();
    const provider = gatewayInput.providerId
      ? database.getAIProvider(gatewayInput.providerId)
      : providers.find((candidate) => candidate.isDefault && candidate.enabled);
    if (!provider) {
      if (gatewayInput.providerId) {
        throw new AppError(404, "AI_PROVIDER_NOT_FOUND", "找不到这个 AI Provider。");
      }
      sendSuccess(res, {
        ok: false,
        status: "no_enabled_default_provider",
        providerId: null,
        message: "没有启用的默认 AI Provider。"
      });
      return;
    }
    if (!provider.enabled) {
      sendSuccess(res, {
        ok: false,
        status: "provider_disabled",
        providerId: provider.providerId,
        message: "这个 AI Provider 已禁用。"
      });
      return;
    }
    const fallbackProviders = gatewayInput.providerId || gatewayInput.fallbackMode === "off"
      ? []
      : providers.filter((candidate) =>
        candidate.enabled &&
        candidate.providerId !== provider.providerId &&
        Boolean(database.getAIProviderSecret(candidate.providerId))
      );
    let firstFailure: unknown;
    for (const candidate of [provider, ...fallbackProviders]) {
      const secret = database.getAIProviderSecret(candidate.providerId);
      if (!secret) {
        const blocked = {
          ok: false,
          status: candidate.apiKeyConfigured ? "kms_not_connected" : "missing_api_key",
          providerId: candidate.providerId,
          message: candidate.apiKeyConfigured
            ? "API Key 目前不可由服务端解密；接入本地 Secret Store 或 KMS/Secret Manager 后才能执行模型调用。"
            : "这个 Provider 还没有配置 API Key。"
        };
        database.recordAIProviderInvocation(candidate, {
          actor: adminActor(req),
          result: "blocked",
          detail: blocked.message
        });
        firstFailure ??= blocked;
        continue;
      }
      const result = await runAIProviderChatCompletion(candidate, secret, gatewayInput);
      database.recordAIProviderInvocation(candidate, {
        actor: adminActor(req),
        result: result.ok ? "success" : "failed",
        detail: result.ok
          ? `chat completion completed; model=${result.model}; totalTokens=${result.usage.totalTokens}`
          : result.message
      });
      if (result.ok) {
        sendSuccess(res, result);
        return;
      }
      firstFailure ??= result;
    }
    sendSuccess(res, firstFailure);
  }));

  // ── Release Check 单项:真实持久化 + 审计历史(x-admin-token)──────────────
  router.get("/admin/release-check/items", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    sendSuccess(res, { items: database.listReleaseCheckItems() });
  }));

  router.patch("/admin/release-check/items/:id", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const id = routeID(req);
    const input = parseRequest(releaseCheckPatchSchema, req.body);
    const row = database.patchReleaseCheckItem(
      id,
      {
        status: input.status,
        severity: input.severity,
        owner: input.owner === undefined ? undefined : redactReleaseSecrets(input.owner),
        evidence: input.evidence === undefined ? undefined : redactReleaseSecrets(input.evidence),
        notes: input.notes === undefined ? undefined : redactReleaseSecrets(input.notes),
      },
      redactReleaseSecrets(input.updatedBy)
    );
    if (!row) {
      throw new AppError(404, "RELEASE_CHECK_ITEM_NOT_FOUND", "找不到这条发布检查项。");
    }
    sendSuccess(res, { item: row });
  }));

  router.get("/admin/release-check/items/:id/history", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const id = routeID(req);
    if (!database.getReleaseCheckItem(id)) {
      throw new AppError(404, "RELEASE_CHECK_ITEM_NOT_FOUND", "找不到这条发布检查项。");
    }
    sendSuccess(res, { history: database.listReleaseCheckHistory(id) });
  }));

  // 运行环境健康探活(x-admin-token):只回非敏感布尔/数字,绝不回任何 secret 值。
  // 用于 Admin「运行环境与发布预检」面板判断 Node 可达 + 对象存储是否已配置。
  router.get("/admin/runtime/health", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const e = process.env;
    const ossConfigured = Boolean(
      e.OSS_REGION?.trim() && e.OSS_ACCESS_KEY_ID?.trim() &&
      e.OSS_ACCESS_KEY_SECRET?.trim() && e.OSS_BUCKET?.trim()
    );
    const quotaRaw = Number.parseInt(e.STORAGE_QUOTA_BYTES?.trim() || "", 10);
    sendSuccess(res, {
      ok: true,
      oss: { configured: ossConfigured },
      storageQuotaBytes: Number.isFinite(quotaRaw) && quotaRaw > 0 ? quotaRaw : 2 * 1024 * 1024 * 1024,
    });
  }));

  // 直播中继生产可用性诊断(x-admin-token):只回非敏感配置事实 + 结论,绝不回 streamKey/secret。
  // 关键风险:PUBLIC_RTMP_HOST 未显式配置时默认 api.kwils.cn,/live/ingest 仍会签发 200,
  // 但这不等于真实 SRS/RTMP 已就绪 —— 此处显式标注为 BLOCKED,避免管理者误判直播已可用。
  router.get("/admin/live/readiness", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    sendSuccess(res, buildLiveRelayReadiness(process.env));
  }));

  return router;
}

const DEFAULT_RTMP_HOST = "api.kwils.cn"; // 与 server/src/config/env.ts 的默认值保持一致

/** 只取 host(去掉可能的 scheme / 端口 / 路径),不暴露完整敏感串。 */
function hostOnly(value: string): string {
  const trimmed = value.trim().replace(/^[a-z]+:\/\//i, "");
  return trimmed.split("/")[0].split(":")[0];
}

/** 纯逻辑:把直播中继的配置事实折叠成诊断结论。输入只读 env 的非敏感项。 */
export function buildLiveRelayReadiness(e: NodeJS.ProcessEnv): {
  rtmpHostConfiguredExplicitly: boolean;
  publicRtmpHostDisplay: string;
  usesDefaultRtmpHost: boolean;
  ingestRouteAvailable: boolean;
  restreamRouteAvailable: boolean;
  dvrHookRouteAvailable: boolean;
  storageConfigured: boolean;
  overall: "READY" | "WARN" | "BLOCKED";
  blockers: string[];
  warnings: string[];
  nextSteps: string[];
} {
  const explicit = (e.PUBLIC_RTMP_HOST?.trim() || "").length > 0;
  const effectiveHost = hostOnly(e.PUBLIC_RTMP_HOST?.trim() || DEFAULT_RTMP_HOST);
  const storageConfigured = Boolean(
    e.OSS_REGION?.trim() && e.OSS_ACCESS_KEY_ID?.trim() &&
    e.OSS_ACCESS_KEY_SECRET?.trim() && e.OSS_BUCKET?.trim()
  );
  // live 路由(/live/ingest、/live/restream、/live/hooks/*)在 app.ts 始终挂载。
  const ingestRouteAvailable = true;
  const restreamRouteAvailable = true;
  const dvrHookRouteAvailable = true;

  const blockers: string[] = [];
  const warnings: string[] = [];
  const nextSteps: string[] = [];

  if (!explicit) {
    blockers.push("PUBLIC_RTMP_HOST 未显式配置(当前用默认 " + DEFAULT_RTMP_HOST + ");/live/ingest 仍会签发地址,但不等于真实 SRS/RTMP 已就绪。");
    nextSteps.push("在部署平台显式配置 PUBLIC_RTMP_HOST 为真实 SRS/RTMP 主机,并部署 SRS。");
  }
  if (!storageConfigured) {
    warnings.push("对象存储(OSS)未配置:直播 DVR 录像可能无法持久化到云空间。");
    nextSteps.push("在 Node 端配置对象存储凭证(OSS_*:Region / Bucket / AccessKey),录像才能持久化。");
  }
  nextSteps.push("用真实 iPhone 登录跑通 ingest → RTMP 推流 → SRS on_publish/forward → DVR on_dvr → 存储/回放/admin 可见。");

  const overall: "READY" | "WARN" | "BLOCKED" =
    blockers.length > 0 ? "BLOCKED" : warnings.length > 0 ? "WARN" : "READY";

  return {
    rtmpHostConfiguredExplicitly: explicit,
    publicRtmpHostDisplay: effectiveHost,
    usesDefaultRtmpHost: !explicit,
    ingestRouteAvailable,
    restreamRouteAvailable,
    dvrHookRouteAvailable,
    storageConfigured,
    overall,
    blockers,
    warnings,
    nextSteps,
  };
}

async function testAIProviderConnection(
  provider: { providerId: string; baseUrl: string },
  apiKey: string
): Promise<{ ok: boolean; status: string; providerId: string; message: string; latencyMs: number | null; models: string[] }> {
  const started = Date.now();
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 8_000);
  try {
    const url = providerModelsURL(provider.baseUrl);
    if (!url) {
      return {
        ok: false,
        status: "invalid_base_url",
        providerId: provider.providerId,
        message: "Provider Base URL 无效，无法测试连接。",
        latencyMs: null,
        models: []
      };
    }
    const response = await fetch(url, {
      method: "GET",
      headers: { Authorization: `Bearer ${apiKey}`, Accept: "application/json" },
      signal: controller.signal
    });
    const latencyMs = Date.now() - started;
    if (!response.ok) {
      return {
        ok: false,
        status: "request_failed",
        providerId: provider.providerId,
        message: `Provider /models 返回 HTTP ${response.status}，请检查 Base URL、Key 或模型服务权限。`,
        latencyMs,
        models: []
      };
    }
    const body = await response.json().catch(() => ({}));
    return {
      ok: true,
      status: "connected",
      providerId: provider.providerId,
      message: "Provider 连接测试通过，已读取模型列表元数据。",
      latencyMs,
      models: extractProviderModels(body)
    };
  } catch (error) {
    const message = error instanceof Error && error.name === "AbortError"
      ? "Provider /models 连接超时。"
      : `Provider 连接失败：${redactReleaseSecrets(error instanceof Error ? error.message : String(error))}`;
    return {
      ok: false,
      status: "request_failed",
      providerId: provider.providerId,
      message,
      latencyMs: Date.now() - started,
      models: []
    };
  } finally {
    clearTimeout(timeout);
  }
}

function providerModelsURL(baseUrl: string): string | undefined {
  try {
    const url = new URL(baseUrl.trim());
    url.pathname = `${url.pathname.replace(/\/$/, "")}/models`;
    url.search = "";
    url.hash = "";
    return url.toString();
  } catch {
    return undefined;
  }
}

function extractProviderModels(body: unknown): string[] {
  if (!body || typeof body !== "object" || !("data" in body)) return [];
  const data = (body as { data?: unknown }).data;
  if (!Array.isArray(data)) return [];
  return data
    .map((item) => item && typeof item === "object" && "id" in item ? String((item as { id: unknown }).id) : "")
    .filter((id) => id.length > 0)
    .slice(0, 20);
}

async function runAIProviderChatCompletion(
  provider: {
    providerId: string;
    baseUrl: string;
    defaultModel: string;
    availableModels: string[];
    temperature: number;
    maxTokens: number;
    supportsJsonMode: boolean;
  },
  apiKey: string,
  input: z.infer<typeof aiGatewayChatSchema>
): Promise<{
  ok: boolean;
  status: string;
  providerId: string;
  model: string;
  content: string;
  usage: { promptTokens: number | null; completionTokens: number | null; totalTokens: number | null };
  costEstimateUsd: null;
  message: string;
}> {
  const model = input.modelName || provider.defaultModel || provider.availableModels[0] || "";
  if (!model) {
    return gatewayFailure(provider.providerId, "missing_model", "Provider 未配置默认模型，无法执行调用。");
  }
  if (input.responseFormat === "json_object" && !provider.supportsJsonMode) {
    return gatewayFailure(provider.providerId, "json_mode_unsupported", "这个 Provider 未标记支持 JSON Mode。", model);
  }
  const url = providerChatCompletionsURL(provider.baseUrl);
  if (!url) {
    return gatewayFailure(provider.providerId, "invalid_base_url", "Provider Base URL 无效，无法执行调用。", model);
  }

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 20_000);
  try {
    const body: Record<string, unknown> = {
      model,
      messages: [
        { role: "system", content: input.systemPrompt },
        { role: "user", content: input.userPrompt }
      ],
      temperature: input.temperature ?? provider.temperature,
      max_tokens: input.maxTokens ?? provider.maxTokens,
      stream: false
    };
    if (input.responseFormat === "json_object") {
      body.response_format = { type: "json_object" };
    }
    const response = await fetch(url, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
        Accept: "application/json"
      },
      body: JSON.stringify(body),
      signal: controller.signal
    });
    if (!response.ok) {
      return gatewayFailure(
        provider.providerId,
        "request_failed",
        `Provider /chat/completions 返回 HTTP ${response.status}，请检查 Base URL、Key、模型名或服务权限。`,
        model
      );
    }
    const payload = await response.json().catch(() => ({}));
    const content = extractChatCompletionContent(payload);
    if (!content.trim()) {
      return gatewayFailure(provider.providerId, "empty_response", "Provider 未返回可用文本内容。", model);
    }
    return {
      ok: true,
      status: "completed",
      providerId: provider.providerId,
      model: extractChatCompletionModel(payload) || model,
      content,
      usage: extractChatCompletionUsage(payload),
      costEstimateUsd: null,
      message: "AI Gateway 调用完成。"
    };
  } catch (error) {
    const message = error instanceof Error && error.name === "AbortError"
      ? "Provider /chat/completions 调用超时。"
      : `Provider 调用失败：${redactReleaseSecrets(error instanceof Error ? error.message : String(error))}`;
    return gatewayFailure(provider.providerId, "request_failed", message, model);
  } finally {
    clearTimeout(timeout);
  }
}

function providerChatCompletionsURL(baseUrl: string): string | undefined {
  try {
    const url = new URL(baseUrl.trim());
    url.pathname = `${url.pathname.replace(/\/$/, "")}/chat/completions`;
    url.search = "";
    url.hash = "";
    return url.toString();
  } catch {
    return undefined;
  }
}

function gatewayFailure(providerId: string, status: string, message: string, model = "") {
  return {
    ok: false,
    status,
    providerId,
    model,
    content: "",
    usage: { promptTokens: null, completionTokens: null, totalTokens: null },
    costEstimateUsd: null,
    message: redactReleaseSecrets(message)
  };
}

function extractChatCompletionContent(payload: unknown): string {
  if (!payload || typeof payload !== "object") return "";
  const choices = (payload as { choices?: unknown }).choices;
  if (!Array.isArray(choices)) return "";
  const first = choices[0];
  if (!first || typeof first !== "object") return "";
  const message = (first as { message?: unknown }).message;
  if (!message || typeof message !== "object") return "";
  const content = (message as { content?: unknown }).content;
  return typeof content === "string" ? content : "";
}

function extractChatCompletionModel(payload: unknown): string {
  if (!payload || typeof payload !== "object") return "";
  const model = (payload as { model?: unknown }).model;
  return typeof model === "string" ? model : "";
}

function extractChatCompletionUsage(payload: unknown): { promptTokens: number | null; completionTokens: number | null; totalTokens: number | null } {
  if (!payload || typeof payload !== "object") {
    return { promptTokens: null, completionTokens: null, totalTokens: null };
  }
  const usage = (payload as { usage?: unknown }).usage;
  if (!usage || typeof usage !== "object") {
    return { promptTokens: null, completionTokens: null, totalTokens: null };
  }
  const promptTokens = numberOrNull((usage as { prompt_tokens?: unknown }).prompt_tokens);
  const completionTokens = numberOrNull((usage as { completion_tokens?: unknown }).completion_tokens);
  const totalTokens = numberOrNull((usage as { total_tokens?: unknown }).total_tokens);
  return { promptTokens, completionTokens, totalTokens };
}

function numberOrNull(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function assertAdminAccess(req: Request): void {
  const configuredToken = process.env.KWILS_ADMIN_INTERNAL_TOKEN?.trim() || "";
  if (!configuredToken) {
    if ((process.env.NODE_ENV?.trim() || "development") === "production") {
      throw new AppError(
        503,
        "ADMIN_INTERNAL_TOKEN_REQUIRED",
        "后台内部调用密钥未配置，已拒绝公开管理接口。"
      );
    }
    return;
  }

  const providedToken = req.get("x-admin-token")?.trim() || "";
  if (!secureTokenEqual(providedToken, configuredToken)) {
    throw new AppError(401, "ADMIN_UNAUTHORIZED", "后台内部调用鉴权失败。");
  }
}

function secureTokenEqual(left: string, right: string): boolean {
  const leftBuffer = Buffer.from(left);
  const rightBuffer = Buffer.from(right);
  return leftBuffer.length === rightBuffer.length && timingSafeEqual(leftBuffer, rightBuffer);
}

function asyncRoute(handler: AsyncRoute) {
  return (req: Request, res: Response, next: NextFunction): void => {
    void handler(req, res).catch(next);
  };
}

function parseRequest<T>(schema: ZodSchema<T>, body: unknown): T {
  const parsed = schema.safeParse(body);
  if (!parsed.success) {
    throw new AppError(400, "INVALID_REQUEST", parsed.error.issues[0]?.message || "请求内容不完整。");
  }
  return parsed.data;
}

function sendSuccess<T>(res: Response, data: T, statusCode = 200): void {
  res.status(statusCode).json({ success: true, data, requestId: res.locals.requestId });
}

function adminActor(req: Request): string {
  return req.get("x-admin-actor")?.trim() || "admin-api";
}

function routeSlug(req: Request): string {
  const slug = req.params.slug;
  if (typeof slug !== "string" || slug.length === 0) {
    throw new AppError(400, "INVALID_REQUEST", "请求参数无效。");
  }
  return slug;
}

function routeID(req: Request): string {
  const id = req.params.id;
  if (typeof id !== "string" || id.length === 0) {
    throw new AppError(400, "INVALID_REQUEST", "请求参数无效。");
  }
  return id;
}
