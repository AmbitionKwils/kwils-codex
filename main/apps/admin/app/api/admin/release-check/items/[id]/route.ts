import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { updateReleaseCheckItem } from "@/lib/media/remote";

const STATUSES = ["通过", "P1 跟进", "P0 阻塞", "范围排除", "待办"];

// Release Check 单项更新代理:校验管理员登录 → 经 remote 写真实后端(token 仅服务端注入)。
export async function PATCH(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  const { id } = await params;
  let body: { status?: string; severity?: string; owner?: string; evidence?: string; notes?: string; updatedBy?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }

  if (!STATUSES.includes(String(body.status))) {
    return NextResponse.json({ error: "status 不合法" }, { status: 400 });
  }
  const updatedBy = typeof body.updatedBy === "string" ? body.updatedBy.trim() : "";
  if (updatedBy.length === 0) {
    return NextResponse.json({ error: "updatedBy(操作人)必填" }, { status: 400 });
  }

  const result = await updateReleaseCheckItem(id, {
    status: String(body.status),
    severity: typeof body.severity === "string" ? body.severity : undefined,
    owner: typeof body.owner === "string" ? body.owner : undefined,
    evidence: typeof body.evidence === "string" ? body.evidence : undefined,
    notes: typeof body.notes === "string" ? body.notes : undefined,
    updatedBy,
  });
  if (!result.ok) {
    return NextResponse.json({ error: result.message ?? "保存失败" }, { status: result.status });
  }
  return NextResponse.json({ item: result.item });
}
