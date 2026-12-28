import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { findProvider, recordProviderAudit, testProviderConnection } from "@/lib/ai-providers";
import { testRemoteAIProvider } from "@/lib/ai-providers-remote";

export async function POST(req: NextRequest) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  if (session.role !== "super_admin") return NextResponse.json({ error: "仅超级管理员可测试" }, { status: 403 });
  let b: { providerId?: string };
  try { b = await req.json(); } catch { return NextResponse.json({ error: "请求格式错误" }, { status: 400 }); }
  if (!b.providerId) return NextResponse.json({ error: "缺少 Provider" }, { status: 400 });
  const remote = await testRemoteAIProvider(b.providerId);
  if (remote.ok && remote.data) {
    return NextResponse.json({ ...remote.data, source: "node" });
  }
  if (remote.configured && remote.status > 0) {
    return NextResponse.json({ error: remote.message ?? "测试 Node Provider 失败", source: "node" }, { status: remote.status });
  }

  const p = b.providerId ? findProvider(b.providerId) : undefined;
  if (!p) return NextResponse.json({ error: "未找到 Provider" }, { status: 404 });
  const result = await testProviderConnection(p);
  recordProviderAudit({
    actor: session.email,
    action: "provider.connection_tested",
    providerId: p.providerId,
    providerName: p.providerName,
    changedFields: [],
    result: result.ok ? "success" : "failure",
    detail: result.ok ? `连接测试成功:${result.latencyMs ?? "unknown"}ms` : `连接测试失败:${result.error ?? "未知错误"}`,
  });
  return NextResponse.json({
    ok: result.ok,
    latencyMs: result.latencyMs ?? null,
    models: result.models ?? [],
    message: result.ok ? "连接成功" : `连接失败:${result.error ?? "未知错误"}`,
    source: "mock-memory",
  });
}
