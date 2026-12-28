import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { getReleaseCheckItems } from "@/lib/media/remote";
import { listRows } from "@/lib/admin/store";

// Release Check 单项列表代理:校验管理员登录 → 经 remote 读真实后端。
// 后端未配置时诚实降级为本地种子(source=mock),保存仍会失败,不假装落库。
export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  const { live, rows } = await getReleaseCheckItems();
  if (live) return NextResponse.json({ items: rows, source: "backend" });
  return NextResponse.json({ items: listRows("release-check"), source: "mock" });
}
