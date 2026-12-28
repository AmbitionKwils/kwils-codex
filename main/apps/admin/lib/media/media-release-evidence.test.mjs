import assert from "node:assert/strict";
import test from "node:test";

import { buildPreflightReport, releaseEvidenceGateItem } from "./media-preflight.mjs";
import { buildReleaseEvidence, redactSecrets, REQUIRED_RELEASE_EVIDENCE_CHECKS } from "./media-release-evidence.mjs";

const readyPreflight = buildPreflightReport({
  live: true,
  eventsReady: true,
  dashboard: { failedJobs: 0 },
});

function passingManual() {
  return Object.fromEntries(
    REQUIRED_RELEASE_EVIDENCE_CHECKS.map((check) => [
      check.id,
      { status: "pass", evidence: `${check.label} 已由 QA 在 2026-06-28 18:00 验证。` },
    ]),
  );
}

test("缺少真机/生产人工证据时,发布证据保持 blocked", () => {
  const evidence = buildReleaseEvidence({
    generatedAt: "2026-06-28T18:00:00+08:00",
    preflight: readyPreflight,
  });

  assert.equal(evidence.ready, false);
  assert.equal(evidence.conclusion, "BLOCKED");
  assert.ok(evidence.blockers.some((item) => item.includes("iPhone 真机采集")));
  assert.ok(evidence.copyText.includes("[PENDING] iPhone 真机采集"));
});

test("自动预检与所有必填人工证据通过时,发布证据 ready", () => {
  const evidence = buildReleaseEvidence({
    generatedAt: "2026-06-28T18:00:00+08:00",
    operator: "QA",
    environment: "prod-cn",
    preflight: readyPreflight,
    manualChecks: passingManual(),
  });

  assert.equal(evidence.ready, true);
  assert.equal(evidence.conclusion, "READY");
  assert.equal(evidence.blockers.length, 0);
  assert.ok(evidence.copyText.includes("结论: READY"));
  assert.ok(evidence.copyText.includes("生产 Node 健康检查"));
});

test("必填项只有 PASS 状态但没有证据文本时仍然 blocked", () => {
  const emptyEvidenceManual = Object.fromEntries(
    REQUIRED_RELEASE_EVIDENCE_CHECKS.map((check) => [check.id, { status: "pass", evidence: "" }]),
  );
  const evidence = buildReleaseEvidence({
    generatedAt: "2026-06-28T18:00:00+08:00",
    preflight: readyPreflight,
    manualChecks: emptyEvidenceManual,
  });

  assert.equal(evidence.ready, false);
  assert.equal(evidence.conclusion, "BLOCKED");
  assert.ok(evidence.blockers.some((item) => item.includes("PASS 但缺少证据文本")));
});

test("自动预检有 blocker 时,人工证据通过也不能 ready", () => {
  const blockedPreflight = buildPreflightReport({
    live: false,
    eventsReady: false,
    dashboard: { failedJobs: 0 },
  });
  const evidence = buildReleaseEvidence({
    preflight: blockedPreflight,
    manualChecks: passingManual(),
  });

  assert.equal(evidence.ready, false);
  assert.equal(evidence.conclusion, "BLOCKED");
  assert.ok(evidence.blockers.some((item) => item.includes("演示数据")));
});

test("发布门禁:acceptedEvidence=false 时 release-evidence-accepted 为 fail(blocker)", () => {
  const report = buildPreflightReport({ live: true, eventsReady: true, dashboard: { failedJobs: 0 }, acceptedEvidence: false });
  const gate = report.checks.find((c) => c.id === "release-evidence-accepted");
  assert.ok(gate, "应包含 accepted evidence 门禁检查项");
  assert.equal(gate.status, "fail");
  assert.equal(report.ready, false);
  assert.ok(report.blockers.some((b) => b.includes("被接受")));
});

test("发布门禁:acceptedEvidence=true 时 release-evidence-accepted 为 pass", () => {
  const report = buildPreflightReport({ live: true, eventsReady: true, dashboard: { failedJobs: 0 }, acceptedEvidence: true });
  const gate = report.checks.find((c) => c.id === "release-evidence-accepted");
  assert.ok(gate);
  assert.equal(gate.status, "pass");
  assert.equal(report.ready, true);
});

test("发布门禁:不传 acceptedEvidence 时不引入该门禁项(向后兼容)", () => {
  const report = buildPreflightReport({ live: true, eventsReady: true, dashboard: { failedJobs: 0 } });
  assert.ok(!report.checks.some((c) => c.id === "release-evidence-accepted"));
});

test("releaseEvidenceGateItem:有 accepted 证据时 pass + 计数", () => {
  const item = releaseEvidenceGateItem({ live: true, hasAccepted: true, acceptedCount: 2 });
  assert.equal(item.id, "release-evidence-accepted");
  assert.equal(item.status, "pass");
  assert.equal(item.acceptedCount, 2);
});

test("releaseEvidenceGateItem:已连后端但无 accepted → blocked", () => {
  const item = releaseEvidenceGateItem({ live: true, hasAccepted: false, acceptedCount: 0 });
  assert.equal(item.status, "blocked");
  assert.ok(item.detail.includes("尚无被接受"));
});

test("releaseEvidenceGateItem:后端未配置 → blocked(不假装通过)", () => {
  const item = releaseEvidenceGateItem({ live: false });
  assert.equal(item.status, "blocked");
  assert.equal(item.acceptedCount, 0);
  assert.ok(item.detail.includes("未配置"));
});

test("releaseEvidenceGateItem:缺省入参 → blocked(安全默认)", () => {
  const item = releaseEvidenceGateItem();
  assert.equal(item.status, "blocked");
});

test("发布证据会脱敏 token/API key,不把内部令牌写进模板", () => {
  const raw = "KWILS_ADMIN_INTERNAL_TOKEN=sk-testsecret1234567890 x-admin-token: abcdefghijklmnopqrstuvwxyz123456 Authorization: Bearer verysecretbearertoken999";
  const redacted = redactSecrets(raw);
  assert.ok(redacted.includes("KWILS_ADMIN_INTERNAL_TOKEN=<redacted>"));
  assert.ok(redacted.includes("x-admin-token: <redacted>"));
  assert.ok(redacted.includes("Authorization: Bearer <redacted>"));
  assert.ok(!redacted.includes("sk-testsecret1234567890"));
  assert.ok(!redacted.includes("abcdefghijklmnopqrstuvwxyz123456"));

  const evidence = buildReleaseEvidence({
    generatedAt: "2026-06-28T18:00:00+08:00",
    operator: raw,
    preflight: readyPreflight,
    manualChecks: {
      ...passingManual(),
      "production-node-health": { status: "pass", evidence: raw },
    },
  });
  assert.ok(!evidence.copyText.includes("sk-testsecret1234567890"));
  assert.ok(!evidence.copyText.includes("abcdefghijklmnopqrstuvwxyz123456"));
});
