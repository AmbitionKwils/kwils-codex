// Release Reviewer Evidence Pack 纯构建器:把发布检查页已经聚合好的"脱敏后状态"
// (标签/状态/计数,绝无 env 值/token)折叠成一份可复制/可下载的 Markdown + JSON 交接包,
// 让审阅人不读仓库也能看懂:现在是什么状态、为什么、下一步按什么顺序做。
//
// 铁律:
// - 纯函数、确定性(generatedAt 由调用方传入);
// - 输入只接受已脱敏的展示数据,不接受 process.env 或任何凭据值;
// - 结论保守:Field QA 未全 accepted / Production Smoke 未 accepted-PASS /
//   Production Chain 未 accepted-PASS / 门禁 missing / 源码基线告警,任何一项都强制 NOT_READY;
// - Production Smoke「BLOCKED 结论被 accepted」永远保留为阻塞(accepted ≠ 生产验证通过);
// - 这是证据交接包,不是发布批准——正文里明说。

import { redactSecrets } from "../media/media-release-evidence.mjs";
import { FIELD_QA_REQUIRED_ITEMS } from "../media/release-cockpit.mjs";

export const PRODUCTION_SMOKE_PLACEHOLDER_COMMAND =
  "cd apps/admin && ADMIN_BROWSER_SMOKE_BASE_URL=https://<已授权后台域名> ADMIN_BROWSER_SMOKE_EMAIL=<QA账号> ADMIN_BROWSER_SMOKE_PASSWORD=<QA密码> npm run browser-smoke:production-env";

export const PRODUCTION_CHAIN_PLACEHOLDER_COMMAND =
  'npm run production-chain:qa -- --operator "<operator-name>"';
export const PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND =
  'npm run production-chain:qa -- --resume runs/production-chain/<timestamp> --operator "<operator-name>"';
export const PRODUCTION_CHAIN_RUNBOOK = "docs/KWILS_PRODUCTION_CHAIN_QA.md";

const FIELD_QA_STATUS_LABEL = {
  missing: "missing · 缺证据",
  manual_pending_review: "已归档 · 待审批",
  accepted: "accepted",
  rejected: "被退回 / 需修改",
  blocked: "blocked · 后端未配置",
};

function fieldQAAllAccepted(fieldQA) {
  const items = Array.isArray(fieldQA?.items) ? fieldQA.items : [];
  return items.length === FIELD_QA_REQUIRED_ITEMS.length && items.every((i) => i.status === "accepted");
}

export function buildReleaseReviewerPack(input = {}) {
  const {
    generatedAt = "",
    overall = "blocked", // RC summary.overall: ready | warn | blocked
    gateBlockers = [],
    gateWarnings = [],
    goalProgress = null, // { milestones: [{label,value}], pillars: [{label,value}] }
    fieldQA = null, // buildFieldQAItemStatuses() 结果
    runtimeReadiness = null, // provenance
    productionSmoke = null, // provenance(含 riskNote)
    productionChain = null, // provenance(含 riskNote)
    sourceControl = null, // interpretSourceControl() 结果
    backendGate = null, // { live, accepted, acceptedCount, detail }
  } = input;

  const blockers = [...gateBlockers.map(String)];
  const warnings = [...gateWarnings.map(String)];
  const nextActions = [];

  // --- Field QA:7 项必须全 accepted ---
  const qaOK = fieldQAAllAccepted(fieldQA);
  const qaItems = Array.isArray(fieldQA?.items) ? fieldQA.items : [];
  if (!qaOK) {
    const notAccepted = qaItems.filter((i) => i.status !== "accepted");
    blockers.push(
      qaItems.length === 0
        ? "7 项真机 Field QA 证据状态不可读(后端未配置或无归档)。"
        : `7 项真机 Field QA 证据未全部 accepted(未就绪 ${notAccepted.length} 项)。`
    );
    nextActions.push(
      "真机补齐 7 项 Field QA 证据并送审:npm run ios:field-qa -- --open-summary → 按 evidence/README 补文件 → --resume 刷新 → /admin/media/dashboard「Field QA 证据导入」归档 → 审批 accepted。"
    );
  }

  // --- Production Smoke:必须是 accepted 且结论非 BLOCKED ---
  const smokeStatus = productionSmoke?.status ?? "missing";
  const smokeBlockedButAccepted = smokeStatus === "accepted" && productionSmoke?.conclusion === "BLOCKED";
  const smokeOK = smokeStatus === "accepted" && !smokeBlockedButAccepted;
  if (!smokeOK) {
    if (smokeBlockedButAccepted) {
      blockers.push(
        "Production Smoke 最新归档结论为 BLOCKED 却被 accepted——accepted 不等于生产验证通过,仍需一次真实生产 PASS 归档。"
      );
    } else {
      blockers.push(`Production Smoke 证据未完成(当前:${productionSmoke?.label ?? "未归档"})。`);
    }
    nextActions.push(
      `真实生产/预生产环境跑 browser smoke 并归档送审(占位符命令,勿写真实值进仓库):${PRODUCTION_SMOKE_PLACEHOLDER_COMMAND};生成的 SUMMARY 粘贴到 /admin/media/dashboard「Production Smoke 证据导入」→ 审批。`
    );
  }

  // --- Production Chain:真机登录 / live ingest / RTMP/SRS / DVR storage / admin / SSE 必须 accepted 且非 BLOCKED ---
  const chainStatus = productionChain?.status ?? "missing";
  const chainBlockedButAccepted = chainStatus === "accepted" && productionChain?.conclusion === "BLOCKED";
  const chainOK = chainStatus === "accepted" && !chainBlockedButAccepted;
  if (!chainOK) {
    if (chainBlockedButAccepted) {
      blockers.push(
        "Production Chain 最新归档结论为 BLOCKED 却被 accepted——accepted 不构成生产链路通过,仍需 8 项齐全的 READY 归档。"
      );
    } else {
      blockers.push(`Production Chain 证据未完成(当前:${productionChain?.label ?? "未归档"})。`);
    }
    nextActions.push(
      `真机登录态验证直播/存储/SSE 生产链路,按 ${PRODUCTION_CHAIN_RUNBOOK} 执行:${PRODUCTION_CHAIN_PLACEHOLDER_COMMAND};补齐文件后:${PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND};再把 SUMMARY.md 粘贴到 /admin/media/dashboard「Production Chain Evidence」归档并审批 accepted。`
    );
  }

  // --- 源码基线 ---
  const scStatus = sourceControl?.status ?? "unknown";
  if (scStatus !== "ok") {
    blockers.push(
      scStatus === "warning"
        ? "源码基线未建立(全树未提交,无回滚点)。"
        : "源码基线状态未知(以 docs/KWILS_FIRST_BASELINE_COMMIT_MANIFEST.md 为准)。"
    );
    nextActions.push(
      "用户按 docs/KWILS_FIRST_BASELINE_COMMIT_MANIFEST.md 亲自执行首次基线提交(先拍板 ambiguous 资产;系统不代为 commit/push)。"
    );
  }

  // --- 后端门禁 ---
  const gateOK = Boolean(backendGate?.accepted);
  if (!gateOK) {
    blockers.push(
      backendGate?.live
        ? "发布证据 accepted 门禁:missing(尚无被接受的归档)。"
        : "后端未配置,accepted 门禁状态不可确认。"
    );
  }

  // --- 结论:保守折叠 ---
  let conclusion;
  if (!qaOK || !smokeOK || !chainOK || !gateOK || scStatus !== "ok" || overall === "blocked") {
    conclusion = "NOT_READY";
  } else if (overall === "warn" || warnings.length > 0) {
    conclusion = "READY_WITH_WARNINGS";
  } else {
    conclusion = "READY";
  }

  // --- Markdown ---
  const milestones = Array.isArray(goalProgress?.milestones) ? goalProgress.milestones : [];
  const pillars = Array.isArray(goalProgress?.pillars) ? goalProgress.pillars : [];
  const md = [];
  md.push(`# Kwils Release Reviewer Pack`);
  md.push("");
  md.push(`> 本文件是**脱敏证据交接包**,供审阅人快速了解发布状态;它不是发布批准,`);
  md.push(`> 发布判定权威仍是后台的 accepted evidence gate + RC 检查行。生成时间:${generatedAt}`);
  md.push("");
  md.push(`## 结论:${conclusion}`);
  md.push("");
  if (blockers.length > 0) {
    md.push(`## 阻塞(${blockers.length})`);
    for (const b of blockers) md.push(`- ${b}`);
    md.push("");
  }
  if (warnings.length > 0) {
    md.push(`## 提醒(${warnings.length})`);
    for (const w of warnings) md.push(`- ${w}`);
    md.push("");
  }
  if (milestones.length > 0 || pillars.length > 0) {
    md.push(`## 目标进度`);
    for (const m of milestones) md.push(`- ${m.label}: ${m.value}%`);
    if (pillars.length > 0) {
      md.push(`- 支柱:${pillars.map((p) => `${p.label} ${p.value}%`).join(" · ")}`);
    }
    md.push("");
  }
  md.push(`## 7 项真机 Field QA 证据`);
  md.push(`| # | 证据项 | 状态 | 说明 |`);
  md.push(`|---|---|---|---|`);
  FIELD_QA_REQUIRED_ITEMS.forEach((def, idx) => {
    const row = qaItems.find((i) => i.id === def.id);
    const status = row ? (FIELD_QA_STATUS_LABEL[row.status] ?? row.status) : "状态不可读";
    const detail = row?.detail ?? "后端未配置或无归档。";
    md.push(`| ${idx + 1} | ${def.label} | ${status} | ${detail} |`);
  });
  md.push("");
  md.push(`## Runtime Readiness 证据溯源`);
  md.push(`- 状态:${runtimeReadiness?.label ?? "不可读"}${runtimeReadiness?.conclusion ? ` · 结论 ${runtimeReadiness.conclusion}` : ""}${runtimeReadiness?.archiveId ? ` · 归档 #${String(runtimeReadiness.archiveId).slice(0, 8)}` : ""}`);
  md.push("");
  md.push(`## Production Smoke 证据溯源`);
  md.push(`- 状态:${productionSmoke?.label ?? "未归档"}${productionSmoke?.conclusion ? ` · 结论 ${productionSmoke.conclusion}` : ""}${productionSmoke?.archiveId ? ` · 归档 #${String(productionSmoke.archiveId).slice(0, 8)}` : ""}`);
  if (productionSmoke?.riskNote) md.push(`- ⚠️ ${productionSmoke.riskNote}`);
  md.push(`- 运行命令(占位符,勿写真实值):\`${PRODUCTION_SMOKE_PLACEHOLDER_COMMAND}\``);
  md.push("");
  md.push(`## Production Chain Evidence`);
  md.push(`- 状态:${productionChain?.label ?? "未归档"}${productionChain?.conclusion ? ` · 结论 ${productionChain.conclusion}` : ""}${productionChain?.archiveId ? ` · 归档 #${String(productionChain.archiveId).slice(0, 8)}` : ""}`);
  if (productionChain?.riskNote) md.push(`- ⚠️ ${productionChain.riskNote}`);
  md.push(`- 需要 8 项真实链路证据:真机登录、/live/ingest、RTMP/SRS、播放/转推、DVR/存储、后台可见、SSE 新鲜度、操作员总结。`);
  md.push(`- Runbook:${PRODUCTION_CHAIN_RUNBOOK}`);
  md.push(`- 创建命令(占位符,勿写真实值):\`${PRODUCTION_CHAIN_PLACEHOLDER_COMMAND}\``);
  md.push(`- Resume 命令(占位符,勿写真实值):\`${PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND}\``);
  md.push("");
  md.push(`## 源码基线`);
  md.push(`- ${sourceControl?.detail ?? "状态未知。"}`);
  md.push(`- 首次提交清单:docs/KWILS_FIRST_BASELINE_COMMIT_MANIFEST.md`);
  md.push("");
  md.push(`## 后端连通性 / accepted 门禁`);
  md.push(`- ${backendGate?.live ? "已连 Node 后端" : "后端未配置(演示降级)"} · accepted 门禁:${gateOK ? `found(${backendGate?.acceptedCount ?? 0})` : "missing"}`);
  if (backendGate?.detail) md.push(`- ${backendGate.detail}`);
  md.push("");
  md.push(`## 下一步人工动作(按顺序)`);
  nextActions.forEach((a, i) => md.push(`${i + 1}. ${a}`));
  md.push("");
  md.push(`---`);
  md.push(`结论解释:NOT_READY=存在未闭环的必需证据;READY_WITH_WARNINGS=必需证据齐备但有跟进项;READY=全部必需证据 accepted 且源码基线已建立。本包不改变、也不能替代发布审批。`);

  // 防御性:整包 Markdown 再过一遍脱敏(输入本应无秘密,双保险)。
  const markdown = redactSecrets(md.join("\n"));

  const json = {
    kind: "kwils-release-reviewer-pack",
    generatedAt,
    conclusion,
    blockers,
    warnings,
    nextActions,
    goalProgress: {
      milestones: milestones.map((m) => ({ label: m.label, value: m.value })),
      pillars: pillars.map((p) => ({ label: p.label, value: p.value })),
    },
    fieldQA: {
      allAccepted: qaOK,
      items: FIELD_QA_REQUIRED_ITEMS.map((def) => {
        const row = qaItems.find((i) => i.id === def.id);
        return { id: def.id, label: def.label, status: row?.status ?? "unreadable" };
      }),
    },
    runtimeReadiness: {
      status: runtimeReadiness?.status ?? "unreadable",
      conclusion: runtimeReadiness?.conclusion ?? null,
      archiveIdPrefix: runtimeReadiness?.archiveId ? String(runtimeReadiness.archiveId).slice(0, 8) : null,
    },
    productionSmoke: {
      status: smokeStatus,
      conclusion: productionSmoke?.conclusion ?? null,
      archiveIdPrefix: productionSmoke?.archiveId ? String(productionSmoke.archiveId).slice(0, 8) : null,
      riskNote: productionSmoke?.riskNote ?? null,
      placeholderCommand: PRODUCTION_SMOKE_PLACEHOLDER_COMMAND,
    },
    productionChain: {
      status: chainStatus,
      conclusion: productionChain?.conclusion ?? null,
      archiveIdPrefix: productionChain?.archiveId ? String(productionChain.archiveId).slice(0, 8) : null,
      riskNote: productionChain?.riskNote ?? null,
      placeholderCommand: PRODUCTION_CHAIN_PLACEHOLDER_COMMAND,
      resumeCommand: PRODUCTION_CHAIN_RESUME_PLACEHOLDER_COMMAND,
      runbook: PRODUCTION_CHAIN_RUNBOOK,
    },
    sourceControl: { status: scStatus },
    backendGate: { live: Boolean(backendGate?.live), accepted: gateOK, acceptedCount: Number(backendGate?.acceptedCount ?? 0) },
    disclaimer: "Evidence handoff only — not a release approval. Authority remains the accepted evidence gate + RC rows.",
  };

  return { conclusion, generatedAt, markdown, json, blockers, warnings, nextActions };
}
