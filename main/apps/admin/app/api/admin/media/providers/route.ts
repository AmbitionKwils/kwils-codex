import { NextResponse } from "next/server";
import { getSession } from "@/lib/admin/session";
import { mediaProviders } from "@/lib/media/store";

export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  return NextResponse.json({ providers: mediaProviders });
}
