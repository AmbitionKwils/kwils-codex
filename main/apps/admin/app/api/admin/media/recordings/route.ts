import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { getRecordings } from "@/lib/media/remote";

export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  const { live, rows } = await getRecordings();
  return NextResponse.json({ recordings: rows, source: live ? "backend" : "mock" });
}
