import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { archiveReleaseEvidence, listReleaseEvidence, type ReleaseEvidenceArchiveInput } from "@/lib/media/remote";

// 发布证据归档代理:校验管理员登录 → 经 remote 转发到 Node /admin/media/release-evidence。
// 内部令牌只由 remote 在服务端注入,绝不进浏览器;证据正文已脱敏,服务端再脱敏一次。
export async function GET() {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });
  const { live, rows } = await listReleaseEvidence();
  return NextResponse.json({ archives: rows, source: live ? "backend" : "mock" });
}

export async function POST(req: NextRequest) {
  const session = await getSession();
  if (!session) return NextResponse.json({ error: "未登录" }, { status: 401 });

  let body: Partial<ReleaseEvidenceArchiveInput>;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }

  const conclusion = body.conclusion;
  if (conclusion !== "READY" && conclusion !== "READY_WITH_WARNINGS" && conclusion !== "BLOCKED") {
    return NextResponse.json({ error: "conclusion 不合法" }, { status: 400 });
  }
  if (typeof body.evidenceText !== "string" || body.evidenceText.trim().length === 0) {
    return NextResponse.json({ error: "缺少证据文本" }, { status: 400 });
  }

  const result = await archiveReleaseEvidence({
    operator: body.operator,
    environment: body.environment,
    conclusion,
    ready: Boolean(body.ready),
    blockers: Array.isArray(body.blockers) ? body.blockers : [],
    warnings: Array.isArray(body.warnings) ? body.warnings : [],
    evidenceText: body.evidenceText,
  });

  if (!result.ok) {
    return NextResponse.json({ error: result.message ?? "归档失败" }, { status: result.status });
  }
  return NextResponse.json({ ok: true, archive: result.archive }, { status: 201 });
}
