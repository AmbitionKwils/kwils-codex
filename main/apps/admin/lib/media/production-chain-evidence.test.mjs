import assert from "node:assert/strict";
import test from "node:test";

import {
  PRODUCTION_CHAIN_ENVIRONMENT,
  PRODUCTION_CHAIN_REQUIRED_ITEMS,
  buildProductionChainArchivePayload,
  buildProductionChainProvenance,
  evaluateProductionChainEvidence,
  parseProductionChainEvidenceText,
} from "./production-chain-evidence.mjs";

const FULL_TEXT = PRODUCTION_CHAIN_REQUIRED_ITEMS.map(
  (item) => `${item.id}: ${item.acceptance}。证据截图/日志已放置,所有敏感 token、stream key 和 signed URL 已打码。`
).join("\n");

function summaryJson(statusById = {}) {
  return JSON.stringify({
    title: "Kwils Production Chain QA Summary",
    environment: PRODUCTION_CHAIN_ENVIRONMENT,
    status: "BLOCKED",
    conclusion: "BLOCKED",
    items: PRODUCTION_CHAIN_REQUIRED_ITEMS.map((item) => {
      const status = statusById[item.id] ?? "PASS";
      return {
        ...item,
        status,
        fileName: item.file,
        evidence:
          status === "PASS"
            ? `${item.label} PASS evidence rtmp://relay/live/${item.id}-stream-secret?sign=signed-token-${item.id}`
            : "",
      };
    }),
  });
}

test("parseProductionChainEvidenceText 识别 8 项生产链路证据", () => {
  const parsed = parseProductionChainEvidenceText(FULL_TEXT);
  assert.equal(parsed.recognized, true);
  assert.equal(parsed.presentItems.length, 8);
  assert.equal(parsed.missingItems.length, 0);
  assert.deepEqual(parsed.presentItems.map((i) => i.id), PRODUCTION_CHAIN_REQUIRED_ITEMS.map((i) => i.id));
});

test("parseProductionChainEvidenceText 支持 generated SUMMARY.json 且只接受 PASS 项", () => {
  const parsed = parseProductionChainEvidenceText(summaryJson());
  assert.equal(parsed.recognized, true);
  assert.equal(parsed.complete, true);
  assert.equal(parsed.presentItems.length, 8);
  assert.equal(parsed.missingItems.length, 0);
  const blob = parsed.presentItems.map((item) => item.evidence).join("\n");
  assert.ok(!blob.includes("stream-secret"));
  assert.ok(!blob.includes("signed-token"));
});

test("SUMMARY.json 中 MANUAL/BLOCKED/缺 evidence 不能让 Production Chain READY", () => {
  const parsed = parseProductionChainEvidenceText(
    summaryJson({
      "real-user-login": "MANUAL",
      "live-ingest-issued": "BLOCKED",
    })
  );
  assert.equal(parsed.recognized, true);
  assert.equal(parsed.complete, false);
  assert.equal(parsed.presentItems.length, 6);
  assert.deepEqual(parsed.missingItems.map((item) => item.id), ["real-user-login", "live-ingest-issued"]);

  const ready = evaluateProductionChainEvidence({ text: summaryJson({ "real-user-login": "MANUAL" }), conclusion: "READY" });
  assert.equal(ready.allowed, false);
  assert.equal(ready.finalConclusion, "BLOCKED");
});

test("malformed SUMMARY.json 安全回退为不可 READY", () => {
  const parsed = parseProductionChainEvidenceText(`{"environment":"${PRODUCTION_CHAIN_ENVIRONMENT}","items":[`);
  assert.equal(parsed.recognized, false);
  assert.equal(parsed.complete, false);
  assert.equal(parsed.presentItems.length, 0);
  assert.equal(parsed.missingItems.length, 8);
});

test("READY / READY_WITH_WARNINGS 在缺项时被挡,BLOCKED 仍允许诚实留痕", () => {
  const partial = `${PRODUCTION_CHAIN_REQUIRED_ITEMS[0].id}: 已登录\n${PRODUCTION_CHAIN_REQUIRED_ITEMS[1].id}: 已签发`;
  const ready = evaluateProductionChainEvidence({ text: partial, conclusion: "READY" });
  assert.equal(ready.allowed, false);
  assert.equal(ready.finalConclusion, "BLOCKED");
  assert.ok(ready.missingItems.length > 0);
  assert.ok(ready.error.includes("缺少"));

  const blocked = evaluateProductionChainEvidence({ text: partial, conclusion: "BLOCKED" });
  assert.equal(blocked.allowed, true);
  assert.equal(blocked.finalConclusion, "BLOCKED");
  assert.ok(blocked.blockers.some((b) => b.includes("Production Chain 证据缺少")));
});

test("buildProductionChainArchivePayload 固定 environment=production-chain 且脱敏", () => {
  const built = buildProductionChainArchivePayload({
    operator: "ops sk-real-looking-secret-123456",
    conclusion: "READY",
    evidenceText: `${FULL_TEXT}\nrtmp://host/live/stream-secret-abcdef1234567890?sign=verylongsignedtoken1234567890`,
  });
  assert.equal(built.ok, true);
  assert.equal(built.payload.environment, PRODUCTION_CHAIN_ENVIRONMENT);
  assert.equal(built.payload.conclusion, "READY");
  assert.equal(built.payload.ready, true);
  const blob = `${built.payload.operator}\n${built.payload.evidenceText}`;
  assert.ok(!blob.includes("sk-real-looking-secret-123456"));
  assert.ok(!blob.includes("verylongsignedtoken1234567890"));
  assert.ok(!blob.includes("stream-secret-abcdef1234567890"));
});

test("buildProductionChainProvenance 只读取 production-chain 最新归档,忽略其它 environment", () => {
  const rows = [
    { id: "smoke", environment: "production-browser-smoke", archived_at: "2026-07-02T10:00:00.000Z", conclusion: "READY", review_decision: "accepted" },
    { id: "old", environment: PRODUCTION_CHAIN_ENVIRONMENT, archived_at: "2026-07-02T11:00:00.000Z", conclusion: "BLOCKED", ready: 0, review_decision: "accepted", blocker_count: 2 },
    { id: "new", environment: PRODUCTION_CHAIN_ENVIRONMENT, archived_at: "2026-07-02T12:00:00.000Z", conclusion: "READY", ready: 1, review_decision: "pending", blocker_count: 0 },
  ];
  const provenance = buildProductionChainProvenance({ live: true, rows });
  assert.equal(provenance.status, "archived");
  assert.equal(provenance.archiveId, "new");
  assert.equal(provenance.conclusion, "READY");
});

test("accepted BLOCKED production-chain 归档持续显示风险", () => {
  const provenance = buildProductionChainProvenance({
    live: true,
    rows: [{ id: "blocked", environment: PRODUCTION_CHAIN_ENVIRONMENT, archived_at: "2026-07-02T12:00:00.000Z", conclusion: "BLOCKED", ready: 0, review_decision: "accepted" }],
  });
  assert.equal(provenance.status, "accepted");
  assert.ok(provenance.riskNote.includes("accepted"));
  assert.ok(provenance.riskNote.includes("不构成生产链路通过"));
});
