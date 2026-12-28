import assert from "node:assert/strict";
import test from "node:test";

import { buildRuntimeReadiness } from "./runtime-readiness.mjs";
import { buildRuntimeReadinessEvidence, buildRuntimeReadinessArchivePayload, redactEvidenceSecrets } from "./runtime-readiness-evidence.mjs";

const FIXED = "2026-06-28T00:00:00.000Z";

test("BLOCKED(缺 env)→ 证据含阻塞项/下一步/占位 env 模板,结论 BLOCKED", () => {
  const report = buildRuntimeReadiness({});
  const ev = buildRuntimeReadinessEvidence(report, { generatedAt: FIXED });

  assert.equal(ev.conclusion, "BLOCKED");
  assert.equal(ev.generatedAt, FIXED);
  assert.equal(ev.source, "/admin/media/config");
  assert.ok(ev.blockers.length > 0, "应有阻塞项");
  assert.ok(ev.blockers.some((b) => b.id === "node-base"));
  assert.ok(ev.nextSteps.length > 0, "应有下一步");
  assert.ok(ev.envTemplate.includes("<same-internal-token-as-node>"), "env 模板保持占位符");
  assert.ok(!ev.envTemplate.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "证据 env 模板不应把内部 token env 名下发到客户端");
  // markdown 与 json 一致体现结论
  assert.ok(ev.markdown.includes("结论: BLOCKED"));
  assert.equal(ev.snapshot.kind, "kwils-runtime-readiness-evidence");
  assert.equal(JSON.parse(ev.json).conclusion, "BLOCKED");
});

test("READY(全部配齐)→ 无阻塞、不输出 env 模板", () => {
  const report = buildRuntimeReadiness({
    baseConfigured: true, baseHost: "api.kwils.cn", tokenConfigured: true,
    nodeReachable: true, releaseItemsLive: true, historyReadable: true,
    evidenceAccepted: true, acceptedCount: 2, sseConfigured: true,
    ossConfigured: true, storageQuotaBytes: 2 * 1024 * 1024 * 1024,
  });
  const ev = buildRuntimeReadinessEvidence(report, { generatedAt: FIXED });

  assert.equal(ev.conclusion, "READY");
  assert.equal(ev.blockers.length, 0);
  assert.equal(ev.nextSteps.length, 0);
  assert.equal(ev.envTemplate, "");
  assert.ok(!ev.markdown.includes("env 模板"), "READY 不应输出 env 模板段");
});

test("WARN(连上但 SSE/OSS 未配)→ 结论 WARN,含警告项", () => {
  const report = buildRuntimeReadiness({
    baseConfigured: true, tokenConfigured: true, nodeReachable: true,
    releaseItemsLive: true, historyReadable: true, evidenceAccepted: true,
    acceptedCount: 1, sseConfigured: false, ossConfigured: false,
  });
  const ev = buildRuntimeReadinessEvidence(report, { generatedAt: FIXED });
  assert.equal(ev.conclusion, "WARN");
  assert.ok(ev.warnings.some((w) => w.id === "sse"));
  assert.ok(ev.warnings.some((w) => w.id === "storage-oss"));
});

test("证据绝不含真实 token / API key / x-admin-token(纵深防御脱敏)", () => {
  // 构造一个被污染的 report(模拟上游意外带入 secret),证据必须脱敏。
  const dirty = {
    overall: "BLOCKED",
    label: "x-admin-token: abcdefghijklmnopqrstuvwxyz123456",
    checks: [
      { id: "x", label: "泄露测试", status: "fail", detail: "KWILS_ADMIN_INTERNAL_TOKEN=sk-supersecrettoken1234567890", fix: "Authorization: Bearer verysecretbearertoken999" },
    ],
    nextSteps: ["sk-anothersecretkey1234567890 需要处理"],
    envTemplate: "KWILS_ADMIN_INTERNAL_TOKEN=<same-internal-token-as-node>",
  };
  const ev = buildRuntimeReadinessEvidence(dirty, { generatedAt: FIXED });
  const blob = ev.json + "\n" + ev.markdown;
  assert.ok(!blob.includes("abcdefghijklmnopqrstuvwxyz123456"), "x-admin-token 值不得出现");
  assert.ok(!blob.includes("sk-supersecrettoken1234567890"), "sk- key 不得出现");
  assert.ok(!blob.includes("verysecretbearertoken999"), "bearer token 不得出现");
  assert.ok(!blob.includes("anothersecretkey1234567890"), "nextSteps 中的 key 不得出现");
  assert.ok(!blob.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "内部 token env 名不得进入证据包");
  assert.ok(!blob.includes("x-admin-token"), "内部 token header 名不得进入证据包");
  // 占位符必须保留(不被误伤)
  assert.ok(blob.includes("<same-internal-token-as-node>"), "占位符应保留");
});

test("归档 payload 映射:BLOCKED → conclusion BLOCKED + ready=false + 阻塞项 + 默认 operator + runtime-readiness env", () => {
  const evidence = buildRuntimeReadinessEvidence(buildRuntimeReadiness({}), { generatedAt: FIXED });
  const p = buildRuntimeReadinessArchivePayload(evidence);
  assert.equal(p.environment, "runtime-readiness");
  assert.equal(p.operator, "Runtime Readiness");
  assert.equal(p.conclusion, "BLOCKED");
  assert.equal(p.ready, false);
  assert.ok(p.blockers.length > 0, "应携带阻塞项(来自 snapshot,非重新解析 markdown)");
  assert.equal(p.evidenceText, evidence.markdown, "evidenceText 用已脱敏 markdown");
});

test("归档 payload 映射:WARN → READY_WITH_WARNINGS + ready=false + 警告项", () => {
  const report = buildRuntimeReadiness({
    baseConfigured: true, tokenConfigured: true, nodeReachable: true,
    releaseItemsLive: true, historyReadable: true, evidenceAccepted: true,
    acceptedCount: 1, sseConfigured: false, ossConfigured: false,
  });
  const p = buildRuntimeReadinessArchivePayload(buildRuntimeReadinessEvidence(report, { generatedAt: FIXED }));
  assert.equal(p.conclusion, "READY_WITH_WARNINGS");
  assert.equal(p.ready, false);
  assert.ok(p.warnings.length > 0);
});

test("归档 payload 映射:READY → READY + ready=true,自定义 operator 生效", () => {
  const report = buildRuntimeReadiness({
    baseConfigured: true, tokenConfigured: true, nodeReachable: true,
    releaseItemsLive: true, historyReadable: true, evidenceAccepted: true,
    acceptedCount: 2, sseConfigured: true, ossConfigured: true, storageQuotaBytes: 2 * 1024 * 1024 * 1024,
  });
  const p = buildRuntimeReadinessArchivePayload(buildRuntimeReadinessEvidence(report, { generatedAt: FIXED }), { operator: "发布经理 A" });
  assert.equal(p.conclusion, "READY");
  assert.equal(p.ready, true);
  assert.equal(p.operator, "发布经理 A");
  assert.equal(p.blockers.length, 0);
});

test("归档 payload 不含真实 token / API key(operator 与正文均脱敏)", () => {
  const report = buildRuntimeReadiness({});
  const p = buildRuntimeReadinessArchivePayload(buildRuntimeReadinessEvidence(report, { generatedAt: FIXED }), { operator: "sk-supersecrettoken1234567890" });
  const blob = JSON.stringify(p);
  assert.ok(!blob.includes("sk-supersecrettoken1234567890"), "operator 中的 key 不得出现");
});

test("redactEvidenceSecrets 不误伤占位符,但替换真实值", () => {
  assert.ok(redactEvidenceSecrets("KWILS_ADMIN_INTERNAL_TOKEN=<same-internal-token-as-node>").includes("<same-internal-token-as-node>"));
  assert.ok(redactEvidenceSecrets("KWILS_ADMIN_INTERNAL_TOKEN=realvalue123").includes("<redacted>"));
});
