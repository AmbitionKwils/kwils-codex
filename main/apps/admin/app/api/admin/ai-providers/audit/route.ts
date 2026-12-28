import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { listProviderAuditLogs } from "@/lib/ai-providers";
import { listRemoteAIProviderAudit } from "@/lib/ai-providers-remote";

export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  if (session.role !== "super_admin") return NextResponse.json({ error: "仅超级管理员可查看 Provider 操作日志" }, { status: 403 });
  const remote = await listRemoteAIProviderAudit();
  if (remote.ok && remote.data) {
    return NextResponse.json({ logs: remote.data.logs, source: "node" });
  }
  if (remote.configured && remote.status > 0) {
    return NextResponse.json({ error: remote.message ?? "读取 Node Provider 审计失败", source: "node" }, { status: remote.status });
  }
  return NextResponse.json({ logs: listProviderAuditLogs(100), source: "mock-memory" });
}
