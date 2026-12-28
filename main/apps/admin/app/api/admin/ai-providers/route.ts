import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { addProvider, encryptApiKey, findProvider, listProviders, recordProviderAudit, withMask, type AIProvider } from "@/lib/ai-providers";
import { createRemoteAIProvider, listRemoteAIProviders } from "@/lib/ai-providers-remote";

async function adminOnly() {
  const session = await getSession();
  if (!session) return { res: NextResponse.json({ error: "未登录" }, { status: 401 }) };
  if (session.role !== "super_admin") return { res: NextResponse.json({ error: "仅超级管理员可管理 Provider" }, { status: 403 }) };
  return { session };
}

export async function GET() {
  const g = await adminOnly();
  if ("res" in g) return g.res;
  const remote = await listRemoteAIProviders();
  if (remote.ok && remote.data) {
    return NextResponse.json({ providers: remote.data.providers, source: "node" });
  }
  if (remote.configured && remote.status > 0) {
    return NextResponse.json({ error: remote.message ?? "读取 Node Provider 失败", source: "node" }, { status: remote.status });
  }
  return NextResponse.json({ providers: listProviders().map(withMask), source: "mock-memory" });
}

export async function POST(req: NextRequest) {
  const g = await adminOnly();
  if ("res" in g) return g.res;
  let b: Partial<AIProvider>;
  try { b = await req.json(); } catch { return NextResponse.json({ error: "请求格式错误" }, { status: 400 }); }
  const id = (b.providerId || `custom-${Date.now().toString(36)}`).toString();
  const remote = await createRemoteAIProvider({ ...b, providerId: id });
  if (remote.ok && remote.data) {
    return NextResponse.json({ provider: remote.data.provider, source: "node" }, { status: remote.status || 201 });
  }
  if (remote.configured && remote.status > 0) {
    return NextResponse.json({ error: remote.message ?? "创建 Node Provider 失败", source: "node" }, { status: remote.status });
  }

  if (findProvider(id)) return NextResponse.json({ error: "providerId 已存在" }, { status: 409 });
  const now = new Date().toISOString();
  const provider: AIProvider = {
    providerId: id,
    providerName: b.providerName || id,
    baseUrl: b.baseUrl || "",
    apiKey: b.apiKey ? encryptApiKey(b.apiKey) : "",
    defaultModel: b.defaultModel || "",
    fallbackModel: b.fallbackModel || "",
    fallbackPriority: typeof b.fallbackPriority === "number" ? b.fallbackPriority : 100,
    availableModels: Array.isArray(b.availableModels) ? b.availableModels : [],
    temperature: typeof b.temperature === "number" ? b.temperature : 0.3,
    maxTokens: typeof b.maxTokens === "number" ? b.maxTokens : 4096,
    supportsToolCalling: !!b.supportsToolCalling,
    supportsVision: !!b.supportsVision,
    supportsFileUpload: !!b.supportsFileUpload,
    supportsJsonMode: b.supportsJsonMode !== false,
    enabled: b.enabled !== false,
    custom: true,
    createdAt: now,
    updatedAt: now,
  };
  addProvider(provider);
  recordProviderAudit({
    actor: g.session.email,
    action: "provider.created",
    providerId: provider.providerId,
    providerName: provider.providerName,
    changedFields: ["providerId", "providerName", "baseUrl", "defaultModel", "fallbackModel", "fallbackPriority", "availableModels", "capabilities", "enabled", ...(b.apiKey ? ["apiKey"] : [])],
    result: "success",
    detail: b.apiKey ? "新增自定义 Provider 并保存 API Key(值已脱敏,不写入日志)" : "新增自定义 Provider(未配置 API Key)",
  });
  return NextResponse.json({ provider: withMask(provider), source: "mock-memory" }, { status: 201 });
}
