import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { getReleaseEvidence } from "@/lib/media/remote";

// 单条发布证据归档读取代理:校验管理员登录 → 经 remote 转发到 Node。
// 内部令牌只由 remote 在服务端注入,绝不进浏览器。
export async function GET(_req: Request, { params }: { params: Promise<{ id: string }> }) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  const { id } = await params;
  const result = await getReleaseEvidence(id);
  if (!result.ok) {
    return NextResponse.json({ error: result.message ?? "读取失败" }, { status: result.status });
  }
  return NextResponse.json({ archive: result.archive });
}
