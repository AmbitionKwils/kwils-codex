import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { getAssets } from "@/lib/media/remote";

export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  const { live, rows } = await getAssets();
  return NextResponse.json({ assets: rows, source: live ? "backend" : "mock" });
}
