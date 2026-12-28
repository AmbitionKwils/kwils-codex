import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { reviewReleaseEvidence, type ReleaseReviewDecision } from "@/lib/media/remote";

const DECISIONS: ReleaseReviewDecision[] = ["pending", "accepted", "rejected", "needs_changes"];

// 发布证据审批代理:校验管理员登录 → 经 remote 转发到 Node。
// 内部令牌只由 remote 在服务端注入,绝不进浏览器。
export async function PATCH(req: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  const { id } = await params;
  let body: { reviewer?: string; decision?: string; note?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }

  if (typeof body.reviewer !== "string" || body.reviewer.trim().length === 0) {
    return NextResponse.json({ error: "reviewer 必填" }, { status: 400 });
  }
  if (!DECISIONS.includes(body.decision as ReleaseReviewDecision)) {
    return NextResponse.json({ error: "decision 不合法" }, { status: 400 });
  }
  const note = typeof body.note === "string" ? body.note : "";
  if ((body.decision === "rejected" || body.decision === "needs_changes") && note.trim().length === 0) {
    return NextResponse.json({ error: "退回 / 需修改 时必须填写审批意见" }, { status: 400 });
  }

  const result = await reviewReleaseEvidence(id, {
    reviewer: body.reviewer,
    decision: body.decision as ReleaseReviewDecision,
    note,
  });
  if (!result.ok) {
    return NextResponse.json({ error: result.message ?? "审批失败" }, { status: result.status });
  }
  return NextResponse.json({ ok: true, archive: result.archive });
}
