import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { patchMediaJob } from "@/lib/media/remote";

// 后台 AI 任务运维代理:校验管理员登录 → 转发到 Node /admin/media/ai-jobs/:id(x-admin-token)。
export async function PATCH(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  const { id } = await params;
  let body: { action?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }
  if (body.action !== "retry" && body.action !== "cancel") {
    return NextResponse.json({ error: "action 必须是 retry 或 cancel" }, { status: 400 });
  }

  const result = await patchMediaJob(id, body.action);
  if (!result.ok) {
    return NextResponse.json({ error: result.message ?? "操作失败" }, { status: result.status });
  }
  return NextResponse.json({ ok: true, job: result.job });
}
