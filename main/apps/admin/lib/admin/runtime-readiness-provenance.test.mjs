import assert from "node:assert/strict";
import test from "node:test";

import { buildRuntimeReadinessProvenance } from "./runtime-readiness-provenance.mjs";

function archive(over = {}) {
  return {
    id: "rrid-1", archived_at: "2026-06-29T10:00:00.000Z", environment: "runtime-readiness",
    operator: "Runtime Readiness", conclusion: "BLOCKED", ready: 0,
    blocker_count: 5, warning_count: 1, evidence_text: "", summary_json: "{}",
    reviewer: "", review_decision: "pending", review_note: "", reviewed_at: "",
    ...over,
  };
}

test("unconfigured:后端未配置(live=false)", () => {
  const p = buildRuntimeReadinessProvenance({ live: false, rows: [archive()] });
  assert.equal(p.status, "unconfigured");
  assert.equal(p.tone, "muted");
  assert.equal(p.archiveId, null);
});

test("missing:已连后端但无 runtime-readiness 归档", () => {
  const p = buildRuntimeReadinessProvenance({ live: true, rows: [archive({ environment: "production/live-node" })] });
  assert.equal(p.status, "missing");
  assert.equal(p.archiveId, null);
});

test("archived(pending):有归档但未审批", () => {
  const p = buildRuntimeReadinessProvenance({ live: true, rows: [archive({ review_decision: "pending" })] });
  assert.equal(p.status, "archived");
  assert.equal(p.reviewDecision, "pending");
  assert.equal(p.archiveId, "rrid-1");
  assert.equal(p.conclusion, "BLOCKED");
  assert.equal(p.ready, false);
  assert.equal(p.blockerCount, 5);
});

test("accepted:已接受(即便 conclusion=BLOCKED 也如实保留)", () => {
  const p = buildRuntimeReadinessProvenance({ live: true, rows: [archive({ review_decision: "accepted", reviewer: "发布经理", reviewed_at: "2026-06-29T11:00:00.000Z", conclusion: "BLOCKED" })] });
  assert.equal(p.status, "accepted");
  assert.equal(p.tone, "ok");
  assert.equal(p.reviewer, "发布经理");
  assert.equal(p.conclusion, "BLOCKED", "accepted 不应隐藏 BLOCKED 风险");
});

test("rejected / needs_changes 映射", () => {
  assert.equal(buildRuntimeReadinessProvenance({ live: true, rows: [archive({ review_decision: "rejected" })] }).status, "rejected");
  assert.equal(buildRuntimeReadinessProvenance({ live: true, rows: [archive({ review_decision: "needs_changes" })] }).status, "needs_changes");
});

test("选择最新一条 runtime-readiness,忽略其他 environment", () => {
  const rows = [
    archive({ id: "old", archived_at: "2026-06-28T00:00:00.000Z", review_decision: "rejected" }),
    archive({ id: "new", archived_at: "2026-06-29T12:00:00.000Z", review_decision: "accepted" }),
    archive({ id: "other-env", environment: "production/live-node", archived_at: "2026-06-30T00:00:00.000Z", review_decision: "accepted" }),
  ];
  const p = buildRuntimeReadinessProvenance({ live: true, rows });
  assert.equal(p.archiveId, "new", "应选最新的 runtime-readiness,而非更晚的其他 environment");
  assert.equal(p.status, "accepted");
});

test("缺省入参 → unconfigured(安全默认)", () => {
  assert.equal(buildRuntimeReadinessProvenance().status, "unconfigured");
});
