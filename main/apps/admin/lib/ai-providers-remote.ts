// Server-side bridge for AI Provider metadata stored by the Node admin API.
// Falls back at the route layer when env is missing or Node is unreachable.
//
// Required deployment env:
//   KWILS_API_BASE_URL = https://api.kwils.cn
//   KWILS_NODE_API_BASE = https://api.kwils.cn
//   KWILS_ADMIN_INTERNAL_TOKEN = <same internal token as Node>

import type { AIProvider, AIProviderAuditLog } from "./ai-providers";

const BASE = (process.env.KWILS_API_BASE_URL || process.env.KWILS_NODE_API_BASE || "").trim().replace(/\/$/, "");
const TOKEN = process.env.KWILS_ADMIN_INTERNAL_TOKEN?.trim();

export type RemoteAIProviderResult<T> = {
  configured: boolean;
  ok: boolean;
  status: number;
  data?: T;
  message?: string;
};

type NodeAIProvider = Omit<AIProvider, "apiKey"> & {
  type: string;
  apiKeyMasked: string;
  apiKeyConfigured: boolean;
  secretStorage: "missing" | "kms_pending" | "local_encrypted";
};

type NodeAIProviderAuditLog = {
  id: string;
  at: string;
  actor: string;
  action: string;
  providerId: string;
  providerName: string;
  changedFields: string[];
  result: string;
  detail: string;
};

export type RemoteAIChatCompletionInput = {
  providerId?: string;
  modelName?: string;
  systemPrompt: string;
  userPrompt: string;
  responseFormat?: "json_object";
  fallbackMode?: "auto" | "off";
  temperature?: number;
  maxTokens?: number;
};

export type RemoteAIChatCompletionResult = {
  ok: boolean;
  status: string;
  providerId: string | null;
  model?: string;
  content?: string;
  usage?: { promptTokens: number | null; completionTokens: number | null; totalTokens: number | null };
  costEstimateUsd?: number | null;
  message: string;
};

export function nodeAIProvidersConfigured(): boolean {
  return Boolean(BASE && TOKEN);
}

async function node<T>(path: string, init: RequestInit = {}): Promise<RemoteAIProviderResult<T>> {
  if (!BASE || !TOKEN) {
    return { configured: false, ok: false, status: 0, message: "Node AI Provider backend is not configured." };
  }
  try {
    const headers = new Headers(init.headers);
    headers.set("x-admin-token", TOKEN);
    if (init.body && !headers.has("Content-Type")) {
      headers.set("Content-Type", "application/json");
    }
    const res = await fetch(`${BASE}${path}`, {
      ...init,
      headers,
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as {
      data?: T;
      error?: { message?: string };
      message?: string;
    };
    if (!res.ok) {
      return {
        configured: true,
        ok: false,
        status: res.status,
        message: json.error?.message ?? json.message ?? `Node AI Provider request failed (${res.status}).`,
      };
    }
    return { configured: true, ok: true, status: res.status, data: json.data };
  } catch {
    return { configured: true, ok: false, status: 0, message: "Node AI Provider backend is unreachable." };
  }
}

function mapProvider(row: NodeAIProvider): AIProvider {
  return {
    providerId: row.providerId,
    providerName: row.providerName,
    type: row.type,
    baseUrl: row.baseUrl,
    apiKey: "",
    apiKeyMasked: row.apiKeyMasked,
    apiKeyConfigured: row.apiKeyConfigured,
    secretStorage: row.secretStorage,
    defaultModel: row.defaultModel,
    fallbackModel: row.fallbackModel,
    fallbackPriority: row.fallbackPriority,
    availableModels: row.availableModels,
    temperature: row.temperature,
    maxTokens: row.maxTokens,
    supportsToolCalling: row.supportsToolCalling,
    supportsVision: row.supportsVision,
    supportsFileUpload: row.supportsFileUpload,
    supportsJsonMode: row.supportsJsonMode,
    enabled: row.enabled,
    isDefault: row.isDefault,
    custom: row.custom,
    lastConnectionTest: row.lastConnectionTest ?? null,
    createdAt: row.createdAt,
    updatedAt: row.updatedAt,
  };
}

function mapAuditAction(action: string): AIProviderAuditLog["action"] {
  if (action === "create") return "provider.created";
  if (action === "key_update") return "provider.api_key.updated";
  if (action === "delete") return "provider.deleted";
  if (action === "test") return "provider.connection_tested";
  return "provider.updated";
}

function mapAuditLog(row: NodeAIProviderAuditLog): AIProviderAuditLog {
  return {
    logId: row.id,
    at: row.at,
    actor: row.actor,
    action: mapAuditAction(row.action),
    providerId: row.providerId,
    providerName: row.providerName,
    changedFields: row.changedFields,
    result: row.result === "success" ? "success" : "failure",
    detail: row.detail,
  };
}

function fallbackType(input: Partial<AIProvider>): string {
  return typeof input.type === "string" && input.type.trim() ? input.type.trim() : "custom";
}

export async function listRemoteAIProviders(): Promise<RemoteAIProviderResult<{ providers: AIProvider[] }>> {
  const result = await node<{ providers: NodeAIProvider[] }>("/admin/ai-providers");
  if (!result.ok || !result.data) {
    return { configured: result.configured, ok: result.ok, status: result.status, message: result.message };
  }
  return {
    ...result,
    data: { providers: result.data.providers.map(mapProvider) },
  };
}

export async function createRemoteAIProvider(
  input: Partial<AIProvider> & { providerId: string }
): Promise<RemoteAIProviderResult<{ provider: AIProvider }>> {
  const result = await node<{ provider: NodeAIProvider }>("/admin/ai-providers", {
    method: "POST",
    body: JSON.stringify({ ...input, type: fallbackType(input) }),
  });
  if (!result.ok || !result.data) {
    return { configured: result.configured, ok: result.ok, status: result.status, message: result.message };
  }
  return {
    ...result,
    data: { provider: mapProvider(result.data.provider) },
  };
}

export async function patchRemoteAIProvider(
  providerId: string,
  input: Record<string, unknown>
): Promise<RemoteAIProviderResult<{ provider: AIProvider }>> {
  const result = await node<{ provider: NodeAIProvider }>(`/admin/ai-providers/${encodeURIComponent(providerId)}`, {
    method: "PATCH",
    body: JSON.stringify(input),
  });
  if (!result.ok || !result.data) {
    return { configured: result.configured, ok: result.ok, status: result.status, message: result.message };
  }
  return {
    ...result,
    data: { provider: mapProvider(result.data.provider) },
  };
}

export async function deleteRemoteAIProvider(providerId: string): Promise<RemoteAIProviderResult<{ deleted: boolean }>> {
  return node<{ deleted: boolean }>(`/admin/ai-providers/${encodeURIComponent(providerId)}`, { method: "DELETE" });
}

export async function testRemoteAIProvider(
  providerId: string
): Promise<RemoteAIProviderResult<{ ok: boolean; status?: string; message?: string; latencyMs?: number | null; models?: string[] }>> {
  return node<{ ok: boolean; status?: string; message?: string; latencyMs?: number | null; models?: string[] }>("/admin/ai-providers/test", {
    method: "POST",
    body: JSON.stringify({ providerId }),
  });
}

export async function listRemoteAIProviderAudit(): Promise<RemoteAIProviderResult<{ logs: AIProviderAuditLog[] }>> {
  const result = await node<{ logs: NodeAIProviderAuditLog[] }>("/admin/ai-providers/audit");
  if (!result.ok || !result.data) {
    return { configured: result.configured, ok: result.ok, status: result.status, message: result.message };
  }
  return {
    ...result,
    data: { logs: result.data.logs.map(mapAuditLog) },
  };
}

export async function sendRemoteAIChatCompletion(
  input: RemoteAIChatCompletionInput
): Promise<RemoteAIProviderResult<RemoteAIChatCompletionResult>> {
  return node<RemoteAIChatCompletionResult>("/admin/ai-gateway/chat-completions", {
    method: "POST",
    body: JSON.stringify(input),
  });
}
