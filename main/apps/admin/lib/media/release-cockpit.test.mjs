import assert from "node:assert/strict";
import test from "node:test";

import {
  FIELD_QA_REQUIRED_ITEMS,
  parseFieldQAEvidenceItems,
  evaluateFieldQAConclusion,
  buildFieldQAItemStatuses,
  cockpitOverallLabel,
  buildProductionSmokeReadiness,
  interpretSourceControl,
} from "./release-cockpit.mjs";

const ALL_IDS = FIELD_QA_REQUIRED_ITEMS.map((i) => i.id);

function summaryMd({ presentIds = [], missingIds = [] } = {}) {
  // 按 device-field-qa.sh 的真实输出行格式拼一段 SUMMARY.md。
  const lines = ["# Kwils 真机 Field QA 证据 — 20260702T120000", ""];
  for (const item of FIELD_QA_REQUIRED_ITEMS) {
    if (presentIds.includes(item.id)) {
      lines.push(`- [ ] **MANUAL**(证据已放,待人工确认内容)${item.label} — \`${item.file}\``);
    } else if (missingIds.includes(item.id)) {
      lines.push(`- [ ] **BLOCKED**(尚无证据)${item.label} — 请把截图存到 \`${item.file}\``);
    }
  }
  return lines.join("\n");
}

function summaryJson({ presentIds = [] } = {}) {
  return JSON.stringify({
    timestamp: "20260702T120000",
    manualChecklist: FIELD_QA_REQUIRED_ITEMS.map((item) => ({
      id: item.id,
      label: item.label,
      file: item.file,
      status: presentIds.includes(item.id) ? "manual" : "blocked",
    })),
  });
}

test("7 项规范定义与脚本 SUMMARY.json 的 id 一一对应且不重复", () => {
  assert.equal(FIELD_QA_REQUIRED_ITEMS.length, 7);
  assert.equal(new Set(ALL_IDS).size, 7);
  assert.ok(ALL_IDS.includes("field-release-qa-summary"));
});

test("解析 SUMMARY.md:MANUAL 计为已放,BLOCKED 计为缺失", () => {
  const parsed = parseFieldQAEvidenceItems(
    summaryMd({ presentIds: ["camera-permission", "capture-start"], missingIds: ALL_IDS.filter((id) => !["camera-permission", "capture-start"].includes(id)) })
  );
  assert.equal(parsed.recognized, true);
  assert.deepEqual(parsed.presentIds.sort(), ["camera-permission", "capture-start"].sort());
  assert.equal(parsed.missingIds.length, 5);
  assert.equal(parsed.unknownIds.length, 0);
});

test("解析 SUMMARY.json:manual 计为已放,blocked 计为缺失", () => {
  const parsed = parseFieldQAEvidenceItems(summaryJson({ presentIds: ALL_IDS }));
  assert.equal(parsed.recognized, true);
  assert.equal(parsed.presentIds.length, 7);
  assert.equal(parsed.missingIds.length, 0);
});

test("识别不到任何一项(粘错内容)→ recognized=false", () => {
  const parsed = parseFieldQAEvidenceItems("随便一段无关文字,没有任何 checklist 痕迹。");
  assert.equal(parsed.recognized, false);
  assert.equal(parsed.unknownIds.length, 7);
});

test("完整证据可以选择 READY(进入待审批,不是自动通过)", () => {
  const parsed = parseFieldQAEvidenceItems(summaryJson({ presentIds: ALL_IDS }));
  const verdict = evaluateFieldQAConclusion({ parsed, conclusion: "READY" });
  assert.equal(verdict.allowed, true);
});

test("不完整证据不能选择 READY / READY_WITH_WARNINGS,并说明缺哪几项", () => {
  const parsed = parseFieldQAEvidenceItems(
    summaryMd({ presentIds: ALL_IDS.filter((id) => id !== "admin-visible"), missingIds: ["admin-visible"] })
  );
  const ready = evaluateFieldQAConclusion({ parsed, conclusion: "READY" });
  assert.equal(ready.allowed, false);
  assert.match(ready.reason, /素材在后台真实可见/);
  const warn = evaluateFieldQAConclusion({ parsed, conclusion: "READY_WITH_WARNINGS" });
  assert.equal(warn.allowed, false);
});

test("无法识别的粘贴内容不能选择 READY;BLOCKED 永远允许(诚实留痕)", () => {
  const parsed = parseFieldQAEvidenceItems("不是 SUMMARY 的内容");
  assert.equal(evaluateFieldQAConclusion({ parsed, conclusion: "READY" }).allowed, false);
  assert.equal(evaluateFieldQAConclusion({ parsed, conclusion: "BLOCKED" }).allowed, true);
});

test("后端未配置 → 每项都是 blocked,不假装可读", () => {
  const r = buildFieldQAItemStatuses({ live: false, archives: [] });
  assert.equal(r.source, "unconfigured");
  assert.ok(r.items.every((i) => i.status === "blocked"));
});

test("已连后端但无归档 → 每项 missing,并指向 ios:field-qa 入口", () => {
  const r = buildFieldQAItemStatuses({ live: true, archives: [] });
  assert.equal(r.source, "none");
  assert.ok(r.items.every((i) => i.status === "missing"));
  assert.match(r.items[0].detail, /ios:field-qa/);
});

test("最新归档 pending 审批 → 已放项 manual_pending_review,缺失项 missing", () => {
  const archives = [
    {
      id: "arch-2",
      environment: "device-field-qa",
      archived_at: "2026-07-02T12:00:00Z",
      review_decision: "pending",
      evidence_text: summaryMd({ presentIds: ["camera-permission"], missingIds: ALL_IDS.filter((id) => id !== "camera-permission") }),
    },
    // 更早的一条 accepted 归档不应被采用(以最新为准)。
    { id: "arch-1", environment: "device-field-qa", archived_at: "2026-07-01T08:00:00Z", review_decision: "accepted", evidence_text: summaryJson({ presentIds: ALL_IDS }) },
  ];
  const r = buildFieldQAItemStatuses({ live: true, archives });
  assert.equal(r.archiveId, "arch-2");
  const cam = r.items.find((i) => i.id === "camera-permission");
  assert.equal(cam.status, "manual_pending_review");
  assert.equal(r.items.filter((i) => i.status === "missing").length, 6);
});

test("归档被 accepted / rejected 时,已放项分别映射 accepted / rejected", () => {
  const mk = (decision) => buildFieldQAItemStatuses({
    live: true,
    archives: [{ id: "a", environment: "device-field-qa", archived_at: "2026-07-02T12:00:00Z", review_decision: decision, evidence_text: summaryJson({ presentIds: ALL_IDS }) }],
  });
  assert.ok(mk("accepted").items.every((i) => i.status === "accepted"));
  assert.ok(mk("rejected").items.every((i) => i.status === "rejected"));
  assert.ok(mk("needs_changes").items.every((i) => i.status === "rejected"));
});

test("非 device-field-qa 环境的归档(如 runtime-readiness)不参与 Field QA 状态", () => {
  const r = buildFieldQAItemStatuses({
    live: true,
    archives: [{ id: "rr", environment: "runtime-readiness", archived_at: "2026-07-02T12:00:00Z", review_decision: "accepted", evidence_text: "..." }],
  });
  assert.equal(r.source, "none");
});

test("cockpit 大标签映射:ready/warn/blocked → READY/READY_WITH_WARNINGS/NOT READY", () => {
  assert.equal(cockpitOverallLabel("ready").code, "READY");
  assert.equal(cockpitOverallLabel("warn").code, "READY_WITH_WARNINGS");
  assert.equal(cockpitOverallLabel("blocked").code, "NOT_READY");
  assert.equal(cockpitOverallLabel(undefined).code, "NOT_READY");
});

test("生产 smoke 就绪度:缺 env 时列出缺哪个变量名(只有名,没有值)", () => {
  const r = buildProductionSmokeReadiness({ hasBaseUrl: false, hasEmail: true, hasPassword: false });
  assert.equal(r.status, "blocked");
  assert.match(r.detail, /ADMIN_BROWSER_SMOKE_BASE_URL/);
  assert.match(r.detail, /ADMIN_BROWSER_SMOKE_PASSWORD/);
  assert.ok(!r.detail.includes("http"), "detail 不应包含任何 URL 值");
});

test("生产 smoke 就绪度:齐备但非 https → blocked;全部齐备 → ready_to_run 且明说不等于验证通过", () => {
  assert.equal(buildProductionSmokeReadiness({ hasBaseUrl: true, hasEmail: true, hasPassword: true, baseUrlIsHttps: false }).status, "blocked");
  const ok = buildProductionSmokeReadiness({ hasBaseUrl: true, hasEmail: true, hasPassword: true, baseUrlIsHttps: true });
  assert.equal(ok.status, "ready_to_run");
  assert.match(ok.detail, /不代表生产验证已通过/);
});

test("源码基线:无提交 → warning 且明说不会代为 commit;未探测到仓库 → unknown", () => {
  const w = interpretSourceControl({ repoDetected: true, hasCommits: false });
  assert.equal(w.status, "warning");
  assert.match(w.detail, /不会代为 commit/);
  assert.equal(interpretSourceControl({ repoDetected: false }).status, "unknown");
  assert.equal(interpretSourceControl({ repoDetected: true, hasCommits: true }).status, "ok");
});
