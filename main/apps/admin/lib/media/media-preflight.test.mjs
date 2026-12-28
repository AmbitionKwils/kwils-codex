import assert from "node:assert/strict";
import test from "node:test";

import { buildPreflightReport } from "./media-preflight.mjs";

const base = { failedJobs: 0 };

test("已连真实后端 + SSE 就绪 + 无失败 → ready", () => {
  const r = buildPreflightReport({ live: true, eventsReady: true, dashboard: base });
  assert.equal(r.ready, true);
  assert.equal(r.overall, "ready");
  assert.equal(r.blockers.length, 0);
  assert.ok(r.qa.length >= 4, "应有 QA 必检清单");
});

test("未连 Node 后端 → blocked,blockers 含明确原因", () => {
  const r = buildPreflightReport({ live: false, eventsReady: false, dashboard: base });
  assert.equal(r.ready, false);
  assert.equal(r.overall, "blocked");
  assert.ok(r.blockers.some((b) => b.includes("演示数据")));
  assert.equal(r.checks.find((c) => c.id === "node-api").status, "fail");
});

test("已连真实但 SSE 未就绪 / 有失败任务 → warn(非阻塞)", () => {
  const r = buildPreflightReport({ live: true, eventsReady: false, dashboard: { failedJobs: 2 } });
  assert.equal(r.ready, true);
  assert.equal(r.overall, "warn");
  assert.equal(r.checks.find((c) => c.id === "sse").status, "warn");
  assert.equal(r.checks.find((c) => c.id === "failed-jobs").status, "warn");
  assert.ok(r.warnings.some((w) => w.includes("2 个失败任务")));
});

test("缺省入参不抛错,给出 blocked 默认", () => {
  const r = buildPreflightReport();
  assert.equal(r.ready, false);
  assert.ok(Array.isArray(r.checks) && r.checks.length === 3);
});
