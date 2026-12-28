// Kwils AI Provider —— 中性的 AI Operations Provider 配置(独立于已移除的旧助手壳)。
// 当前是纯内存 mock 存储(无 fs 持久化,避免 Turbopack NFT trace 警告);接口对外只返回掩码,绝不返回完整 key。
// 生产环境需要接入数据库 + KMS/Secrets Manager,不要把真实 key 写进源码或 seed。

export type ProviderId =
  | "openai" | "claude" | "deepseek" | "hunyuan" | "qwen"
  | "gemini" | "openrouter" | "siliconflow" | "ollama" | string;

export interface AIProvider {
  providerId: ProviderId;
  providerName: string;
  type?: string;
  baseUrl: string;
  apiKey: string;            // mock 加密/占位;接口返回时仅给 masked
  apiKeyMasked?: string;
  apiKeyConfigured?: boolean;
  secretStorage?: "missing" | "kms_pending" | "local_encrypted";
  defaultModel: string;
  fallbackModel?: string;
  fallbackPriority?: number;
  availableModels: string[];
  temperature: number;
  maxTokens: number;
  supportsToolCalling: boolean;
  supportsVision: boolean;
  supportsFileUpload: boolean;
  supportsJsonMode: boolean;
  enabled: boolean;
  isDefault?: boolean;
  custom?: boolean;
  lastConnectionTest?: {
    status: string;
    testedAt: string;
    latencyMs: number | null;
    modelCount: number;
    message: string;
  } | null;
  createdAt: string;
  updatedAt: string;
}

export interface AIProviderAuditLog {
  logId: string;
  at: string;
  actor: string;
  action: "provider.created" | "provider.updated" | "provider.api_key.updated" | "provider.deleted" | "provider.connection_tested";
  providerId: string;
  providerName: string;
  changedFields: string[];
  result: "success" | "failure";
  detail: string;
}

const ENC_PREFIX = "enc:v1:";

export function encryptApiKey(key: string): string {
  if (!key) return "";
  if (key.startsWith(ENC_PREFIX)) return key;
  return `${ENC_PREFIX}${encodeURIComponent(key).split("").reverse().join("")}`;
}
export function decryptApiKey(value: string): string {
  if (!value) return "";
  if (!value.startsWith(ENC_PREFIX)) return value;
  return decodeURIComponent(value.slice(ENC_PREFIX.length).split("").reverse().join(""));
}
export function maskKey(key: string): string {
  const raw = decryptApiKey(key);
  if (!raw) return "";
  if (raw.length <= 8) return "••••";
  return `${raw.slice(0, 4)}••••${raw.slice(-4)}`;
}
export function withMask(p: AIProvider): AIProvider {
  return { ...p, apiKey: "", apiKeyMasked: maskKey(p.apiKey) };
}

const now = "2026-06-18T00:00:00Z";

const SEED: AIProvider[] = [
  { providerId: "deepseek", providerName: "DeepSeek", baseUrl: "https://api.deepseek.com/v1", apiKey: "", defaultModel: "deepseek-chat", fallbackModel: "deepseek-reasoner", fallbackPriority: 100, availableModels: ["deepseek-chat", "deepseek-reasoner"], temperature: 0.3, maxTokens: 4096, supportsToolCalling: true, supportsVision: false, supportsFileUpload: false, supportsJsonMode: true, enabled: true, isDefault: true, createdAt: now, updatedAt: now },
  { providerId: "qwen", providerName: "通义千问", baseUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1", apiKey: "", defaultModel: "qwen-max", fallbackModel: "qwen-plus", fallbackPriority: 100, availableModels: ["qwen-max", "qwen-plus", "qwen-vl-max"], temperature: 0.3, maxTokens: 4096, supportsToolCalling: true, supportsVision: true, supportsFileUpload: false, supportsJsonMode: true, enabled: false, createdAt: now, updatedAt: now },
  { providerId: "hunyuan", providerName: "腾讯混元", baseUrl: "https://api.hunyuan.cloud.tencent.com/v1", apiKey: "", defaultModel: "hunyuan-pro", fallbackModel: "hunyuan-standard", fallbackPriority: 100, availableModels: ["hunyuan-pro", "hunyuan-standard"], temperature: 0.3, maxTokens: 4096, supportsToolCalling: true, supportsVision: true, supportsFileUpload: false, supportsJsonMode: true, enabled: false, createdAt: now, updatedAt: now },
  { providerId: "siliconflow", providerName: "硅基流动 SiliconFlow", baseUrl: "https://api.siliconflow.cn/v1", apiKey: "", defaultModel: "Qwen/Qwen2.5-72B-Instruct", fallbackModel: "deepseek-ai/DeepSeek-V3", fallbackPriority: 100, availableModels: ["Qwen/Qwen2.5-72B-Instruct", "deepseek-ai/DeepSeek-V3"], temperature: 0.3, maxTokens: 4096, supportsToolCalling: true, supportsVision: false, supportsFileUpload: false, supportsJsonMode: true, enabled: false, createdAt: now, updatedAt: now },
  { providerId: "openai", providerName: "OpenAI", baseUrl: "https://api.openai.com/v1", apiKey: "", defaultModel: "gpt-4o", fallbackModel: "gpt-4o-mini", fallbackPriority: 100, availableModels: ["gpt-4o", "gpt-4o-mini"], temperature: 0.3, maxTokens: 4096, supportsToolCalling: true, supportsVision: true, supportsFileUpload: true, supportsJsonMode: true, enabled: false, createdAt: now, updatedAt: now },
  { providerId: "ollama", providerName: "Ollama 本地模型", baseUrl: "http://localhost:11434/v1", apiKey: "", defaultModel: "qwen2.5:14b", fallbackModel: "llama3.1:8b", fallbackPriority: 100, availableModels: ["qwen2.5:14b", "llama3.1:8b"], temperature: 0.3, maxTokens: 4096, supportsToolCalling: false, supportsVision: false, supportsFileUpload: false, supportsJsonMode: false, enabled: false, createdAt: now, updatedAt: now },
];

// 进程内存储(无 fs)。重启重置为 SEED;真实持久化可后续接 Node env / DB。
const store: AIProvider[] = SEED.map((p) => ({ ...p }));
const auditLogs: AIProviderAuditLog[] = [];

export function listProviders(): AIProvider[] { return store; }
export function findProvider(id: string): AIProvider | undefined { return store.find((p) => p.providerId === id); }
export function addProvider(p: AIProvider): void { store.push(p); }
export function removeProvider(id: string): boolean {
  const i = store.findIndex((p) => p.providerId === id);
  if (i < 0) return false;
  store.splice(i, 1);
  return true;
}
export function recordProviderAudit(input: Omit<AIProviderAuditLog, "logId" | "at">): AIProviderAuditLog {
  const row: AIProviderAuditLog = {
    ...input,
    logId: `provider-audit-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`,
    at: new Date().toISOString(),
  };
  auditLogs.unshift(row);
  if (auditLogs.length > 300) auditLogs.length = 300;
  return row;
}
export function listProviderAuditLogs(limit = 100): AIProviderAuditLog[] {
  return auditLogs.slice(0, Math.max(0, Math.min(limit, 300)));
}

export async function testProviderConnection(p: AIProvider): Promise<{ ok: boolean; latencyMs?: number; models?: string[]; error?: string }> {
  const key = decryptApiKey(p.apiKey);
  const url = `${p.baseUrl.replace(/\/$/, "")}/models`;
  const started = Date.now();
  try {
    const res = await fetch(url, { headers: key ? { Authorization: `Bearer ${key}` } : {}, signal: AbortSignal.timeout(8000) });
    const latencyMs = Date.now() - started;
    if (!res.ok) {
      p.lastConnectionTest = {
        status: "request_failed",
        testedAt: new Date().toISOString(),
        latencyMs,
        modelCount: 0,
        message: `HTTP ${res.status}`,
      };
      return { ok: false, latencyMs, error: `HTTP ${res.status}` };
    }
    const data = (await res.json().catch(() => ({}))) as { data?: Array<{ id?: string }> };
    const models = Array.isArray(data?.data) ? data.data.map((m) => m.id).filter((x): x is string => Boolean(x)) : [];
    p.lastConnectionTest = {
      status: "connected",
      testedAt: new Date().toISOString(),
      latencyMs,
      modelCount: models.length,
      message: "Provider 连接测试通过，已读取模型列表元数据。",
    };
    return { ok: true, latencyMs, models };
  } catch (e) {
    const error = e instanceof Error ? e.message : "连接失败";
    p.lastConnectionTest = {
      status: "request_failed",
      testedAt: new Date().toISOString(),
      latencyMs: null,
      modelCount: 0,
      message: error,
    };
    return { ok: false, error };
  }
}
