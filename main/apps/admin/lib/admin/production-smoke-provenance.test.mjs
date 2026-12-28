import assert from "node:assert/strict";
import test from "node:test";

import { buildProductionSmokeProvenance } from "./production-smoke-provenance.mjs";

function row(over = {}) {
  return {
    id: "psm-1",
    environment: "production-browser-smoke",
    archived_at: "2026-07-02T12:00:00.000Z",
    operator: "QA",
    conclusion: "BLOCKED",
    ready: 0,
    blocker_count: 2,
    warning_count: 1,
    reviewer: "",
    review_decision: "pending",
    reviewed_at: "",
    review_note: "",
    ...over,
  };
}

test("后端未配置 → unconfigured,不假装有证据", () => {
  const p = buildProductionSmokeProvenance({ live: false, rows: [row()] });
  assert.equal(p.status, "unconfigured");
  assert.equal(p.archiveId, null);
});

test("已连后端但无 production-smoke 归档 → missing", () => {
  const p = buildProductionSmokeProvenance({ live: true, rows: [] });
  assert.equal(p.status, "missing");
});

test("其它 environment(device-field-qa / runtime-readiness)不参与", () => {
  const p = buildProductionSmokeProvenance({
    live: true,
    rows: [row({ environment: "device-field-qa" }), row({ environment: "runtime-readiness", id: "rr" })],
  });
  assert.equal(p.status, "missing");
});

test("最新归档 pending → archived(待审批),保留结论/计数/id", () => {
  const p = buildProductionSmokeProvenance({ live: true, rows: [row()] });
  assert.equal(p.status, "archived");
  assert.equal(p.archiveId, "psm-1");
  assert.equal(p.conclusion, "BLOCKED");
  assert.equal(p.blockerCount, 2);
  assert.equal(p.warningCount, 1);
});

test("accepted / rejected / needs_changes 分别正确映射,带 reviewer/时间", () => {
  const mk = (d) =>
    buildProductionSmokeProvenance({
      live: true,
      rows: [row({ review_decision: d, reviewer: "审批人", reviewed_at: "2026-07-02T13:00:00.000Z", conclusion: "READY", ready: 1 })],
    });
  assert.equal(mk("accepted").status, "accepted");
  assert.equal(mk("rejected").status, "rejected");
  assert.equal(mk("needs_changes").status, "needs_changes");
  assert.equal(mk("accepted").reviewer, "审批人");
  assert.equal(mk("accepted").riskNote, null);
});

test("取最新一条:较新的 pending 覆盖较旧的 accepted", () => {
  const p = buildProductionSmokeProvenance({
    live: true,
    rows: [
      row({ id: "old", archived_at: "2026-07-01T08:00:00.000Z", review_decision: "accepted", conclusion: "READY" }),
      row({ id: "new", archived_at: "2026-07-02T12:00:00.000Z", review_decision: "pending" }),
    ],
  });
  assert.equal(p.archiveId, "new");
  assert.equal(p.status, "archived");
});

test("BLOCKED 归档被 accepted → 状态 accepted 但持续显示风险,不隐藏", () => {
  const p = buildProductionSmokeProvenance({
    live: true,
    rows: [row({ review_decision: "accepted", conclusion: "BLOCKED" })],
  });
  assert.equal(p.status, "accepted");
  assert.ok(p.riskNote && p.riskNote.includes("不构成生产环境验证通过"));
});
