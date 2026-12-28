import assert from "node:assert/strict";
import test from "node:test";

import { buildHealthSummary, eventsConfigured } from "./media-health.mjs";

const base = { totalAssets: 5, activeUploads: 1, activeAIJobs: 2, failedJobs: 0, storageBytes: 0, estimatedAICost: 0 };

test("真实数据 + 实时就绪 + 无失败 → 正常,无告警", () => {
  const h = buildHealthSummary({ live: true, eventsReady: true, dashboard: base });
  assert.equal(h.overall.tone, "ok");
  assert.equal(h.source.tone, "live");
  assert.equal(h.realtime.tone, "live");
  assert.equal(h.warnings.length, 0);
});

test("真实数据 + 有失败任务 → 需关注 + 失败告警 + 失败指标 warn", () => {
  const h = buildHealthSummary({ live: true, eventsReady: true, dashboard: { ...base, failedJobs: 3 } });
  assert.equal(h.overall.tone, "warn");
  assert.ok(h.warnings.some((w) => w.includes("3 个失败任务")));
  assert.equal(h.metrics.find((m) => m.key === "failedJobs").tone, "warn");
});

test("未连真实后端 → 演示模式 + 明确告警(不假装真实/实时)", () => {
  const h = buildHealthSummary({ live: false, eventsReady: false, dashboard: base });
  assert.equal(h.overall.tone, "demo");
  assert.equal(h.source.tone, "demo");
  assert.equal(h.realtime.tone, "demo");
  assert.ok(h.warnings.some((w) => w.includes("演示数据")));
});

test("真实数据但实时未就绪 → 提示仍可手动刷新", () => {
  const h = buildHealthSummary({ live: true, eventsReady: false, dashboard: base });
  assert.equal(h.source.tone, "live");
  assert.equal(h.realtime.tone, "demo");
  assert.ok(h.warnings.some((w) => w.includes("实时事件未就绪")));
});

test("eventsConfigured:base+token 齐全→true;缺任一→false", () => {
  assert.equal(eventsConfigured({ KWILS_API_BASE_URL: "https://x", KWILS_ADMIN_INTERNAL_TOKEN: "t" }), true);
  assert.equal(eventsConfigured({ KWILS_NODE_API_BASE: "https://x", KWILS_ADMIN_INTERNAL_TOKEN: "t" }), true);
  assert.equal(eventsConfigured({ KWILS_API_BASE_URL: "https://x" }), false);
  assert.equal(eventsConfigured({ KWILS_ADMIN_INTERNAL_TOKEN: "t" }), false);
  assert.equal(eventsConfigured({}), false);
});
