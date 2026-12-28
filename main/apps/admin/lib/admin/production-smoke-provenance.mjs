// Production Smoke 证据溯源(provenance)纯逻辑:从 listReleaseEvidence() 的 archives 里
// 筛出最新 environment === "production-browser-smoke" 的归档,折叠成发布检查页可追溯的状态。
// 与 runtime-readiness-provenance / Field QA 追踪并列,互不混用环境标识。
//
// 设计约束(与既有 provenance 一致):
// - 纯函数;只读非敏感归档字段;不参与门禁计算(发布门禁仍由 accepted evidence gate + RC 行决定,
//   Production Smoke 归档存在≠可发布)。
// - 后端未配置(live=false)→ unconfigured,诚实降级。
// - 最新归档结论为 BLOCKED 时,即便后来被 accepted,也要持续显示风险(riskNote),不隐藏。

import { PRODUCTION_SMOKE_ENVIRONMENT } from "../media/production-smoke-evidence-import.mjs";

const STATUS_META = {
  unconfigured: { label: "后端未配置", tone: "muted" },
  missing: { label: "未归档", tone: "warn" },
  archived: { label: "已归档 · 待审批", tone: "info" },
  accepted: { label: "已接受(accepted)", tone: "ok" },
  rejected: { label: "已退回(rejected)", tone: "danger" },
  needs_changes: { label: "需修改(needs_changes)", tone: "warn" },
};

function decisionToStatus(decision) {
  switch (decision) {
    case "accepted": return "accepted";
    case "rejected": return "rejected";
    case "needs_changes": return "needs_changes";
    case "pending":
    default: return "archived";
  }
}

function emptyResult(status) {
  return {
    status,
    ...STATUS_META[status],
    archiveId: null, archivedAt: null, operator: null,
    conclusion: null, ready: false, blockerCount: 0, warningCount: 0,
    reviewer: null, reviewDecision: null, reviewedAt: null, reviewNote: null,
    riskNote: null,
  };
}

export function buildProductionSmokeProvenance({ live = false, rows = [] } = {}) {
  if (!live) return emptyResult("unconfigured");

  const candidates = (Array.isArray(rows) ? rows : []).filter(
    (r) => r && r.environment === PRODUCTION_SMOKE_ENVIRONMENT
  );
  if (candidates.length === 0) return emptyResult("missing");

  // 最新一条(archived_at 倒序,并列用 id 兜底稳定)。
  const latest = candidates.slice().sort((a, b) => {
    const at = String(b.archived_at ?? "").localeCompare(String(a.archived_at ?? ""));
    return at !== 0 ? at : String(b.id ?? "").localeCompare(String(a.id ?? ""));
  })[0];

  const decision = latest.review_decision || "pending";
  const status = decisionToStatus(decision);
  const conclusion = latest.conclusion || null;

  // BLOCKED 归档被 accepted:归档可以接受(留痕),但它不是"生产验证通过"——必须持续可见。
  const riskNote =
    conclusion === "BLOCKED" && status === "accepted"
      ? "注意:该归档结论为 BLOCKED(如缺 env/安全退出/存在失败页面),即便审批 accepted,也不构成生产环境验证通过;仍需一次真实生产 PASS 归档。"
      : null;

  return {
    status,
    ...STATUS_META[status],
    archiveId: latest.id ?? null,
    archivedAt: latest.archived_at ?? null,
    operator: latest.operator || null,
    conclusion,
    ready: Boolean(latest.ready),
    blockerCount: Number(latest.blocker_count) || 0,
    warningCount: Number(latest.warning_count) || 0,
    reviewer: latest.reviewer || null,
    reviewDecision: decision,
    reviewedAt: latest.reviewed_at || null,
    reviewNote: latest.review_note || null,
    riskNote,
  };
}
