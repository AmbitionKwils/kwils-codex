import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { getDashboard } from "@/lib/media/remote";

export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  const { live, data } = await getDashboard();
  return NextResponse.json({ dashboard: data, source: live ? "backend" : "mock" });
}
