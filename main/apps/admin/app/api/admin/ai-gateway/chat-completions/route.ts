import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { sendRemoteAIChatCompletion } from "@/lib/ai-providers-remote";

export async function POST(req: NextRequest) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  if (session.role !== "super_admin") return NextResponse.json({ error: "仅超级管理员可调用 AI Gateway" }, { status: 403 });

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }

  const remote = await sendRemoteAIChatCompletion(body as Parameters<typeof sendRemoteAIChatCompletion>[0]);
  if (remote.ok && remote.data) {
    return NextResponse.json({ ...remote.data, source: "node" }, { status: remote.status || 200 });
  }
  if (!remote.configured) {
    return NextResponse.json({
      ok: false,
      status: "node_not_configured",
      providerId: null,
      message: "Node AI Gateway backend is not configured.",
      source: "node",
    }, { status: 503 });
  }

  return NextResponse.json({
    error: remote.message ?? "AI Gateway Node request failed.",
    source: "node",
  }, { status: remote.status || 502 });
}
