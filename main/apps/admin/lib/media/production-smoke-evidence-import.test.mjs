import assert from "node:assert/strict";
import test from "node:test";

import {
  PRODUCTION_SMOKE_ENVIRONMENT,
  buildProductionSmokeArchivePayload,
  parseProductionSmokeEvidence,
} from "./production-smoke-evidence-import.mjs";

function summaryJson(overrides = {}) {
  return JSON.stringify({
    schemaVersion: 1,
    title: "Production Browser Smoke Evidence",
    mode: "production-env",
    environment: PRODUCTION_SMOKE_ENVIRONMENT,
    baseUrlKind: "production-looking",
    startedAt: "2026-07-02T12:00:00.000Z",
    finishedAt: "2026-07-02T12:01:00.000Z",
    status: "PASS",
    reason: "",
    pages: [{ path: "/admin/media/config", status: "PASS", required: ["运行环境"], forbidden: [], error: "" }],
    redaction: { passwordPersisted: false, tokenPersisted: false, cookiePersisted: false },
    ...overrides,
  });
}

test("parseProductionSmokeEvidence 识别 production-env PASS summary", () => {
  const parsed = parseProductionSmokeEvidence(summaryJson());

  assert.equal(parsed.recognized, true);
  assert.equal(parsed.mode, "production-env");
  assert.equal(parsed.status, "PASS");
  assert.equal(parsed.environment, PRODUCTION_SMOKE_ENVIRONMENT);
  assert.equal(parsed.pageCount, 1);
  assert.equal(parsed.passCount, 1);
  assert.equal(parsed.blockedOrFailCount, 0);
});

test("production-env PASS 可以归档 READY,environment 固定 production-browser-smoke", () => {
  const result = buildProductionSmokeArchivePayload({
    operator: "Release QA",
    conclusion: "READY",
    summaryText: summaryJson(),
  });

  assert.equal(result.ok, true);
  assert.equal(result.payload.environment, PRODUCTION_SMOKE_ENVIRONMENT);
  assert.equal(result.payload.conclusion, "READY");
  assert.equal(result.payload.ready, true);
  assert.deepEqual(result.payload.blockers, []);
  assert.equal(result.payload.operator, "Release QA");
});

test("BLOCKED/FAIL summary 不能归档 READY,只能 BLOCKED 留痕", () => {
  for (const status of ["BLOCKED", "FAIL"]) {
    const result = buildProductionSmokeArchivePayload({
      operator: "Release QA",
      conclusion: "READY",
      summaryText: summaryJson({ status, reason: `${status} for test` }),
    });

    assert.equal(result.ok, true);
    assert.equal(result.payload.conclusion, "BLOCKED");
    assert.equal(result.payload.ready, false);
    assert.ok(result.payload.blockers.some((b) => b.includes(status)));
  }
});

test("fallback/live-local summary 不允许伪装 production smoke READY", () => {
  const result = buildProductionSmokeArchivePayload({
    operator: "Release QA",
    conclusion: "READY_WITH_WARNINGS",
    summaryText: summaryJson({ mode: "fallback", environment: "fallback-admin-browser-smoke", status: "PASS" }),
  });

  assert.equal(result.ok, true);
  assert.equal(result.payload.environment, PRODUCTION_SMOKE_ENVIRONMENT);
  assert.equal(result.payload.conclusion, "BLOCKED");
  assert.equal(result.payload.ready, false);
  assert.ok(result.payload.blockers.some((b) => b.includes("production-env")));
});

test("空文本或无法识别文本拒绝归档", () => {
  assert.equal(buildProductionSmokeArchivePayload({ summaryText: " " }).ok, false);
  const unknown = buildProductionSmokeArchivePayload({ summaryText: "普通日志,不是 SUMMARY" });
  assert.equal(unknown.ok, false);
  assert.match(unknown.error, /SUMMARY/);
});

test("操作人和正文里的 token 会被防御性脱敏", () => {
  const result = buildProductionSmokeArchivePayload({
    operator: "sk-supersecret1234567890",
    conclusion: "BLOCKED",
    summaryText: summaryJson({
      status: "BLOCKED",
      reason: "Authorization: Bearer verysecretbearertoken999 x-admin-token: abcdefghijklmnopqrstuvwxyz123456",
    }),
  });
  const blob = JSON.stringify(result.payload);

  assert.equal(result.ok, true);
  assert.ok(!blob.includes("sk-supersecret1234567890"));
  assert.ok(!blob.includes("verysecretbearertoken999"));
  assert.ok(!blob.includes("abcdefghijklmnopqrstuvwxyz123456"));
});
