import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { encryptApiKey, findProvider, listProviders, recordProviderAudit, removeProvider, withMask } from "@/lib/ai-providers";
import { deleteRemoteAIProvider, patchRemoteAIProvider } from "@/lib/ai-providers-remote";

async function adminOnly() {
  const session = await getSession();
  if (!session) return { res: NextResponse.json({ error: "未登录" }, { status: 401 }) };
  if (session.role !== "super_admin") return { res: NextResponse.json({ error: "仅超级管理员可管理 Provider" }, { status: 403 }) };
  return { session };
}

export async function PATCH(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const g = await adminOnly();
  if ("res" in g) return g.res;
  const { id } = await params;
  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return NextResponse.json({ error: "请求格式错误" }, { status: 400 }); }

  const remote = await patchRemoteAIProvider(id, b);
  if (remote.ok && remote.data) {
    return NextResponse.json({ provider: remote.data.provider, source: "node" });
  }
  if (remote.configured && remote.status > 0) {
    return NextResponse.json({ error: remote.message ?? "更新 Node Provider 失败", source: "node" }, { status: remote.status });
  }

  const p = findProvider(id);
  if (!p) return NextResponse.json({ error: "未找到 Provider" }, { status: 404 });
  const changedFields: string[] = [];
  if (b.isDefault === true) {
    listProviders().forEach((x) => (x.isDefault = false));
    changedFields.push("isDefault");
  }
  if (typeof b.apiKey === "string" && b.apiKey && !b.apiKey.includes("••")) {
    p.apiKey = encryptApiKey(b.apiKey);
    changedFields.push("apiKey");
  }
  for (const k of ["providerName", "baseUrl", "defaultModel", "fallbackModel", "fallbackPriority", "availableModels", "temperature", "maxTokens", "supportsToolCalling", "supportsVision", "supportsFileUpload", "supportsJsonMode", "enabled", "isDefault"] as const) {
    if (k in b) {
      (p as unknown as Record<string, unknown>)[k] = b[k];
      if (!changedFields.includes(k)) changedFields.push(k);
    }
  }
  p.updatedAt = new Date().toISOString();
  if (changedFields.length > 0) {
    recordProviderAudit({
      actor: g.session.email,
      action: changedFields.length === 1 && changedFields[0] === "apiKey" ? "provider.api_key.updated" : "provider.updated",
      providerId: p.providerId,
      providerName: p.providerName,
      changedFields,
      result: "success",
      detail: changedFields.includes("apiKey") ? "更新 Provider 配置;API Key 值已脱敏,不写入日志" : "更新 Provider 配置",
    });
  }
  return NextResponse.json({ provider: withMask(p), source: "mock-memory" });
}

export async function DELETE(_req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const g = await adminOnly();
  if ("res" in g) return g.res;
  const { id } = await params;
  const remote = await deleteRemoteAIProvider(id);
  if (remote.ok && remote.data) {
    return NextResponse.json({ ok: remote.data.deleted, source: "node" });
  }
  if (remote.configured && remote.status > 0) {
    return NextResponse.json({ error: remote.message ?? "删除 Node Provider 失败", source: "node" }, { status: remote.status });
  }

  const p = findProvider(id);
  if (!p) return NextResponse.json({ error: "未找到 Provider" }, { status: 404 });
  if (!p.custom) return NextResponse.json({ error: "内置 Provider 不可删除,可停用" }, { status: 400 });
  removeProvider(id);
  recordProviderAudit({
    actor: g.session.email,
    action: "provider.deleted",
    providerId: p.providerId,
    providerName: p.providerName,
    changedFields: ["deleted"],
    result: "success",
    detail: "删除自定义 Provider",
  });
  return NextResponse.json({ ok: true, source: "mock-memory" });
}
