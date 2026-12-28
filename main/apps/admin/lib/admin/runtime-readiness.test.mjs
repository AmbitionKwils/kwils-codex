import assert from "node:assert/strict";
import test from "node:test";

import { buildRuntimeReadiness } from "./runtime-readiness.mjs";

function statusOf(report, id) {
  return report.checks.find((c) => c.id === id)?.status;
}

test("缺 env(无 base/token)→ base+token fail,整体 BLOCKED,给出 env 模板与下一步", () => {
  const r = buildRuntimeReadiness({});
  assert.equal(statusOf(r, "node-base"), "fail");
  assert.equal(statusOf(r, "internal-token"), "fail");
  assert.equal(statusOf(r, "node-reachable"), "fail");
  assert.equal(r.overall, "BLOCKED");
  assert.ok(r.envTemplate.includes("<same-internal-token-as-node>"));
  assert.ok(r.nextSteps.length > 0);
});

test("仅 base → token fail,整体 BLOCKED", () => {
  const r = buildRuntimeReadiness({ baseConfigured: true, baseHost: "api.kwils.cn" });
  assert.equal(statusOf(r, "node-base"), "pass");
  assert.equal(statusOf(r, "internal-token"), "fail");
  assert.equal(r.overall, "BLOCKED");
  assert.ok(r.envTemplate.includes("<same-internal-token-as-node>"));
});

test("仅 token → base fail,整体 BLOCKED", () => {
  const r = buildRuntimeReadiness({ tokenConfigured: true });
  assert.equal(statusOf(r, "internal-token"), "pass");
  assert.equal(statusOf(r, "node-base"), "fail");
  assert.equal(r.overall, "BLOCKED");
});

test("已配 base+token 但后端不可达 → 探活 fail,整体 BLOCKED", () => {
  const r = buildRuntimeReadiness({
    baseConfigured: true, baseHost: "api.kwils.cn", tokenConfigured: true,
    nodeReachable: false,
  });
  assert.equal(statusOf(r, "node-base"), "pass");
  assert.equal(statusOf(r, "internal-token"), "pass");
  assert.equal(statusOf(r, "node-reachable"), "fail");
  assert.equal(r.overall, "BLOCKED");
  assert.equal(r.envTemplate, ""); // env 已配齐则不再给模板
});

test("真实后端全部可用 + 证据 accepted + SSE + OSS → 整体 READY,无 env 模板", () => {
  const r = buildRuntimeReadiness({
    baseConfigured: true, baseHost: "api.kwils.cn", tokenConfigured: true,
    nodeReachable: true, releaseItemsLive: true, historyReadable: true,
    evidenceAccepted: true, acceptedCount: 2, sseConfigured: true,
    ossConfigured: true, storageQuotaBytes: 2 * 1024 * 1024 * 1024,
  });
  assert.equal(r.overall, "READY");
  for (const c of r.checks) assert.equal(c.status, "pass", `${c.id} 应 pass`);
  assert.equal(r.envTemplate, "");
  assert.equal(r.nextSteps.length, 0);
});

test("连上但 SSE/OSS 未配 + 证据未 accepted → evidence fail 使整体 BLOCKED;若证据已接受则 WARN", () => {
  const blocked = buildRuntimeReadiness({
    baseConfigured: true, tokenConfigured: true, nodeReachable: true,
    releaseItemsLive: true, historyReadable: true,
    evidenceAccepted: false, sseConfigured: false, ossConfigured: false,
  });
  assert.equal(blocked.overall, "BLOCKED"); // evidence-gate fail

  const warn = buildRuntimeReadiness({
    baseConfigured: true, tokenConfigured: true, nodeReachable: true,
    releaseItemsLive: true, historyReadable: true,
    evidenceAccepted: true, acceptedCount: 1, sseConfigured: false, ossConfigured: false,
  });
  assert.equal(warn.overall, "WARN"); // 仅 SSE/OSS 提醒
  assert.equal(statusOf(warn, "sse"), "warn");
  assert.equal(statusOf(warn, "storage-oss"), "warn");
});

test("输出绝不含真实 token:configured 状态只描述,不回传值", () => {
  const r = buildRuntimeReadiness({ baseConfigured: true, baseHost: "api.kwils.cn", tokenConfigured: true, nodeReachable: true });
  const json = JSON.stringify(r);
  assert.ok(!/KWILS_ADMIN_INTERNAL_TOKEN=[^<\n]/.test(json), "不得回传真实 token 值");
  assert.ok(json.includes("configured") || json.includes("已配置"));
});

test("直播中继未显式配置 PUBLIC_RTMP_HOST → live-relay fail 并阻塞整体", () => {
  const r = buildRuntimeReadiness({
    baseConfigured: true, baseHost: "api.kwils.cn", tokenConfigured: true,
    nodeReachable: true, releaseItemsLive: true, historyReadable: true,
    evidenceAccepted: true, acceptedCount: 1, sseConfigured: true,
    ossConfigured: true,
    liveRelay: {
      live: true,
      overall: "BLOCKED",
      publicRtmpHostDisplay: "api.kwils.cn",
      usesDefaultRtmpHost: true,
      blockers: ["PUBLIC_RTMP_HOST 未显式配置;ingest 可签发不等于真实 SRS/RTMP 可用。"],
      warnings: [],
      nextSteps: ["显式配置 PUBLIC_RTMP_HOST 并部署真实 SRS。"],
    },
  });
  assert.equal(statusOf(r, "live-relay"), "fail");
  assert.equal(r.overall, "BLOCKED");
  assert.ok(r.checks.find((c) => c.id === "live-relay")?.detail.includes("ingest 可签发"));
});

test("直播中继后端未配置 → live-relay unknown,不假装 READY", () => {
  const r = buildRuntimeReadiness({
    baseConfigured: true, baseHost: "api.kwils.cn", tokenConfigured: true,
    nodeReachable: true, releaseItemsLive: true, historyReadable: true,
    evidenceAccepted: true, acceptedCount: 1, sseConfigured: true,
    ossConfigured: true,
    liveRelay: { live: false },
  });
  assert.equal(statusOf(r, "live-relay"), "unknown");
  assert.equal(r.overall, "WARN");
});
