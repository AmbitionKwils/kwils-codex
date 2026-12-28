import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { getAIJobs } from "@/lib/media/remote";

export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  const { live, rows } = await getAIJobs();
  return NextResponse.json({ jobs: rows, source: live ? "backend" : "mock" });
}
