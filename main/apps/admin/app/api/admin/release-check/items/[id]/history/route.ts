import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { listReleaseCheckItemHistory } from "@/lib/media/remote";

// Release Check 单项审计历史代理:校验管理员登录 → 经 remote 读真实后端。
export async function GET(_req: Request, { params }: { params: Promise<{ id: string }> }) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  const { id } = await params;
  const result = await listReleaseCheckItemHistory(id);
  if (!result.ok) {
    return NextResponse.json({ error: result.message ?? "读取失败" }, { status: result.status });
  }
  return NextResponse.json({ history: result.history });
}
