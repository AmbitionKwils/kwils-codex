// Runtime Readiness 证据溯源(provenance)纯逻辑:从 listReleaseEvidence() 返回的 archives
// 里筛出最新 environment === "runtime-readiness" 的归档,折叠成「发布检查」页可追溯展示的状态。
//
// 设计约束:
// - 纯函数;只读取非敏感归档字段;不做门禁计算(发布门禁仍由 accepted evidence gate / summary 决定)。
// - 后端未配置(live=false)→ unconfigured,诚实降级,不假装有证据。
// - BLOCKED 但被 accepted 也如实展示(accepted + conclusion=BLOCKED),不隐藏风险。

const RUNTIME_ENV = "runtime-readiness";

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

export function buildRuntimeReadinessProvenance({ live = false, rows = [] } = {}) {
  if (!live) {
    return {
      status: "unconfigured",
      ...STATUS_META.unconfigured,
      archiveId: null, archivedAt: null, operator: null,
      conclusion: null, ready: false, blockerCount: 0, warningCount: 0,
      reviewer: null, reviewDecision: null, reviewedAt: null, reviewNote: null,
    };
  }

  const candidates = (Array.isArray(rows) ? rows : []).filter(
    (r) => r && r.environment === RUNTIME_ENV
  );

  if (candidates.length === 0) {
    return {
      status: "missing",
      ...STATUS_META.missing,
      archiveId: null, archivedAt: null, operator: null,
      conclusion: null, ready: false, blockerCount: 0, warningCount: 0,
      reviewer: null, reviewDecision: null, reviewedAt: null, reviewNote: null,
    };
  }

  // 选最新一条(archived_at ISO 字符串倒序;并列时用 id 兜底稳定)。
  const latest = candidates.slice().sort((a, b) => {
    const at = String(b.archived_at ?? "").localeCompare(String(a.archived_at ?? ""));
    return at !== 0 ? at : String(b.id ?? "").localeCompare(String(a.id ?? ""));
  })[0];

  const decision = latest.review_decision || "pending";
  const status = decisionToStatus(decision);

  return {
    status,
    ...STATUS_META[status],
    archiveId: latest.id ?? null,
    archivedAt: latest.archived_at ?? null,
    operator: latest.operator || null,
    conclusion: latest.conclusion || null,
    ready: Boolean(latest.ready),
    blockerCount: Number(latest.blocker_count) || 0,
    warningCount: Number(latest.warning_count) || 0,
    reviewer: latest.reviewer || null,
    reviewDecision: decision,
    reviewedAt: latest.reviewed_at || null,
    reviewNote: latest.review_note || null,
  };
}
