import assert from "node:assert/strict";
import test from "node:test";

import {
  buildReleaseReviewerPack,
  PRODUCTION_CHAIN_PLACEHOLDER_COMMAND,
  PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND,
  PRODUCTION_CHAIN_RUNBOOK,
  PRODUCTION_SMOKE_PLACEHOLDER_COMMAND,
} from "./release-reviewer-pack.mjs";
import { FIELD_QA_REQUIRED_ITEMS, buildFieldQAItemStatuses } from "../media/release-cockpit.mjs";

const GEN = "2026-07-02T15:00:00.000Z";

function acceptedFieldQA() {
  return {
    source: "archive",
    archiveId: "fq-1",
    reviewDecision: "accepted",
    items: FIELD_QA_REQUIRED_ITEMS.map((i) => ({ ...i, status: "accepted", detail: "已审批。" })),
  };
}

function acceptedSmoke(over = {}) {
  return {
    status: "accepted", label: "已接受(accepted)", tone: "ok",
    archiveId: "ps-1", conclusion: "READY", ready: true,
    blockerCount: 0, warningCount: 0, riskNote: null, ...over,
  };
}

function fullyReadyInput(over = {}) {
  return {
    generatedAt: GEN,
    overall: "ready",
    gateBlockers: [],
    gateWarnings: [],
    goalProgress: { milestones: [{ label: "Internal Beta", value: 75 }], pillars: [{ label: "Admin", value: 78 }] },
    fieldQA: acceptedFieldQA(),
    runtimeReadiness: { status: "accepted", label: "已接受(accepted)", conclusion: "READY", archiveId: "rr-1" },
    productionSmoke: acceptedSmoke(),
    productionChain: { status: "accepted", label: "已接受(accepted)", conclusion: "READY", archiveId: "pc-1", riskNote: null },
    sourceControl: { status: "ok", detail: "仓库已有提交基线。" },
    backendGate: { live: true, accepted: true, acceptedCount: 2, detail: "已存在 accepted 归档。" },
    ...over,
  };
}

function fullyBlockedInput() {
  return {
    generatedAt: GEN,
    overall: "blocked",
    gateBlockers: ["发布证据未被 accepted,RC 不可通过。"],
    goalProgress: { milestones: [{ label: "Internal Beta", value: 75 }], pillars: [] },
    fieldQA: buildFieldQAItemStatuses({ live: false, archives: [] }),
    runtimeReadiness: { status: "unconfigured", label: "后端未配置", conclusion: null, archiveId: null },
    productionSmoke: { status: "unconfigured", label: "后端未配置", conclusion: null, archiveId: null, riskNote: null },
    productionChain: { status: "unconfigured", label: "后端未配置", conclusion: null, archiveId: null, riskNote: null },
    sourceControl: { status: "warning", detail: "仓库尚无任何提交(全树 untracked)…" },
    backendGate: { live: false, accepted: false, acceptedCount: 0, detail: "后端未配置。" },
  };
}

test("全阻塞状态 → NOT_READY,下一步动作按序且不含任何密钥形态", () => {
  const pack = buildReleaseReviewerPack(fullyBlockedInput());
  assert.equal(pack.conclusion, "NOT_READY");
  assert.ok(pack.nextActions[0].includes("ios:field-qa"), "第 1 步应是 Field QA");
  assert.ok(pack.nextActions[1].includes("browser-smoke:production-env"), "第 2 步应是生产 smoke");
  assert.ok(pack.nextActions.some((a) => a.includes("FIRST_BASELINE_COMMIT_MANIFEST")), "应含基线提交动作");
  const blob = pack.markdown + JSON.stringify(pack.json);
  assert.ok(!/sk-[A-Za-z0-9_-]{8,}/.test(blob));
  assert.ok(!/eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\./.test(blob));
  assert.ok(!/Bearer [A-Za-z0-9._-]{16,}/.test(blob));
});

test("Field QA 全 accepted 但 Production Smoke 缺失 → 仍 NOT_READY", () => {
  const pack = buildReleaseReviewerPack(
    fullyReadyInput({ productionSmoke: { status: "missing", label: "未归档", conclusion: null, archiveId: null, riskNote: null } })
  );
  assert.equal(pack.conclusion, "NOT_READY");
  assert.ok(pack.blockers.some((b) => b.includes("Production Smoke")));
});

test("Production Smoke BLOCKED 结论被 accepted → 仍 NOT_READY,并明说 accepted≠生产验证通过", () => {
  const pack = buildReleaseReviewerPack(
    fullyReadyInput({
      productionSmoke: acceptedSmoke({ conclusion: "BLOCKED", ready: false, riskNote: "注意:该归档结论为 BLOCKED…不构成生产环境验证通过…" }),
    })
  );
  assert.equal(pack.conclusion, "NOT_READY");
  assert.ok(pack.blockers.some((b) => b.includes("accepted 不等于生产验证通过")));
});

test("Production Chain 未 accepted 或 BLOCKED-accepted → NOT_READY,并进入 Markdown/JSON", () => {
  const missing = buildReleaseReviewerPack(
    fullyReadyInput({ productionChain: { status: "missing", label: "未归档", conclusion: null, archiveId: null, riskNote: null } })
  );
  assert.equal(missing.conclusion, "NOT_READY");
  assert.ok(missing.blockers.some((b) => b.includes("Production Chain")));
  assert.ok(missing.markdown.includes("## Production Chain Evidence"));
  assert.equal(missing.json.productionChain.status, "missing");

  const blockedAccepted = buildReleaseReviewerPack(
    fullyReadyInput({
      productionChain: {
        status: "accepted",
        label: "已接受(accepted)",
        conclusion: "BLOCKED",
        archiveId: "pc-blocked",
        riskNote: "accepted 不构成生产链路通过",
      },
    })
  );
  assert.equal(blockedAccepted.conclusion, "NOT_READY");
  assert.ok(blockedAccepted.markdown.includes("accepted 不构成生产链路通过"));
});

test("源码基线 warning → 仍 NOT_READY;全部就绪且有基线 → READY", () => {
  const scWarn = buildReleaseReviewerPack(fullyReadyInput({ sourceControl: { status: "warning", detail: "未提交" } }));
  assert.equal(scWarn.conclusion, "NOT_READY");

  const ready = buildReleaseReviewerPack(fullyReadyInput());
  assert.equal(ready.conclusion, "READY");
});

test("必需项齐备但 RC overall=warn → READY_WITH_WARNINGS", () => {
  const pack = buildReleaseReviewerPack(fullyReadyInput({ overall: "warn", gateWarnings: ["有 1 项 P1 跟进。"] }));
  assert.equal(pack.conclusion, "READY_WITH_WARNINGS");
});

test("Markdown 含 7 项 Field QA 表格与免责声明;JSON 结构化且脱敏", () => {
  const pack = buildReleaseReviewerPack(fullyBlockedInput());
  for (const item of FIELD_QA_REQUIRED_ITEMS) {
    assert.ok(pack.markdown.includes(item.label), `表格缺少:${item.label}`);
  }
  assert.ok(pack.markdown.includes("| # | 证据项 | 状态 | 说明 |"));
  assert.ok(pack.markdown.includes("不是发布批准"));
  assert.equal(pack.json.kind, "kwils-release-reviewer-pack");
  assert.equal(pack.json.fieldQA.items.length, 7);
  assert.equal(pack.json.generatedAt, GEN);
  assert.ok(pack.json.disclaimer.includes("not a release approval"));
});

test("占位符命令存在,且 Markdown/JSON 无 env 值形态(只有 <占位符>)", () => {
  const pack = buildReleaseReviewerPack(fullyBlockedInput());
  assert.ok(pack.markdown.includes(PRODUCTION_SMOKE_PLACEHOLDER_COMMAND));
  assert.ok(PRODUCTION_SMOKE_PLACEHOLDER_COMMAND.includes("<QA账号>"));
  assert.ok(PRODUCTION_SMOKE_PLACEHOLDER_COMMAND.includes("<QA密码>"));
  assert.ok(PRODUCTION_SMOKE_PLACEHOLDER_COMMAND.includes("https://<已授权后台域名>"));
  // 不允许出现"看起来像真实赋值"的 env 值(占位符尖括号除外)。
  assert.ok(!/ADMIN_BROWSER_SMOKE_PASSWORD=[^<]/.test(pack.markdown));
  assert.ok(!/ADMIN_BROWSER_SMOKE_BASE_URL=https:\/\/[^<]/.test(pack.markdown));
});

test("Production Chain handoff 暴露 runner 命令和 runbook,但不改变门禁权威", () => {
  const pack = buildReleaseReviewerPack(fullyBlockedInput());

  assert.ok(pack.markdown.includes(PRODUCTION_CHAIN_PLACEHOLDER_COMMAND), "Markdown 应包含创建 evidence run 命令");
  assert.ok(pack.markdown.includes(PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND), "Markdown 应包含 resume 命令");
  assert.ok(pack.markdown.includes(PRODUCTION_CHAIN_RUNBOOK), "Markdown 应包含 runbook 链接");
  assert.ok(pack.nextActions.some((a) => a.includes("production-chain:qa") && a.includes(PRODUCTION_CHAIN_RUNBOOK)), "nextActions 应指导 runner + runbook");
  assert.equal(pack.json.productionChain.placeholderCommand, PRODUCTION_CHAIN_PLACEHOLDER_COMMAND);
  assert.equal(pack.json.productionChain.resumeCommand, PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND);
  assert.equal(pack.json.productionChain.runbook, PRODUCTION_CHAIN_RUNBOOK);
  assert.ok(pack.markdown.includes("本包不改变、也不能替代发布审批"), "Reviewer pack 仍必须声明不替代发布审批");
});

test("确定性:同一输入两次构建输出一致", () => {
  const a = buildReleaseReviewerPack(fullyBlockedInput());
  const b = buildReleaseReviewerPack(fullyBlockedInput());
  assert.equal(a.markdown, b.markdown);
  assert.deepEqual(a.json, b.json);
});
