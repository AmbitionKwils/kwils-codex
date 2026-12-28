import { redactSecrets } from "./media-release-evidence.mjs";

export const PRODUCTION_CHAIN_ENVIRONMENT = "production-chain";

export const PRODUCTION_CHAIN_REQUIRED_ITEMS = [
  {
    id: "real-user-login",
    label: "真实用户登录",
    file: "01-real-user-login.png/txt",
    capture: "真机 App 已用 QA 账号登录,截图或摘要不得含 token/手机号等隐私。",
    acceptance: "能证明是已认证 App 状态,且敏感信息已打码",
  },
  {
    id: "live-ingest-issued",
    label: "/live/ingest 已签发",
    file: "02-live-ingest-issued.txt",
    capture: "记录接口返回了配置化中继端点的时间和环境类别。",
    acceptance: "只写端点类别/环境/时间,stream key 与 signed URL 必须打码",
  },
  {
    id: "rtmp-srs-ingest",
    label: "RTMP/SRS 收到推流",
    file: "03-rtmp-srs-ingest.png/txt",
    capture: "SRS/relay dashboard 或服务日志显示 active stream/session。",
    acceptance: "能看到真实会话时间,stream key 已打码",
  },
  {
    id: "restream-or-playback",
    label: "转推/播放可探测",
    file: "04-restream-or-playback.png/txt",
    capture: "播放截图、播放器 URL 类别或探测摘要。",
    acceptance: "证明可播放或可探测,签名 URL 已打码",
  },
  {
    id: "dvr-storage-object",
    label: "DVR/存储对象生成",
    file: "05-dvr-storage-object.png/txt",
    capture: "对象存储或后台对象元数据截图/摘要。",
    acceptance: "包含 bucket/path 类别、大小、时间,不含凭据/签名 URL",
  },
  {
    id: "admin-recording-visible",
    label: "后台录像可见",
    file: "06-admin-recording-visible.png/txt",
    capture: "后台 recordings/assets 可见该会话或 remote id。",
    acceptance: "能把 App 运行与后台记录对应起来,不暴露内部令牌",
  },
  {
    id: "sse-freshness",
    label: "SSE/刷新新鲜度",
    file: "07-sse-freshness.txt",
    capture: "SSE 事件时间戳或手动刷新后的数据更新时间。",
    acceptance: "证明数据变化发生在本次真机运行之后",
  },
  {
    id: "operator-summary",
    label: "操作员总结",
    file: "08-operator-summary.md",
    capture: "设备、场馆/网络、起止时间、通过项、风险和未解决问题。",
    acceptance: "非空总结,不含密钥或真实隐私数据",
  },
];

const VALID_CONCLUSIONS = new Set(["READY", "READY_WITH_WARNINGS", "BLOCKED"]);

const STATUS_META = {
  unconfigured: { label: "后端未配置", tone: "muted" },
  missing: { label: "未归档", tone: "warn" },
  archived: { label: "已归档 · 待审批", tone: "info" },
  accepted: { label: "已接受(accepted)", tone: "ok" },
  rejected: { label: "已退回(rejected)", tone: "danger" },
  needs_changes: { label: "需修改(needs_changes)", tone: "warn" },
};

function safeConclusion(value) {
  return VALID_CONCLUSIONS.has(value) ? value : "BLOCKED";
}

function chainRedact(value) {
  return redactSecrets(value)
    .replace(/(rtmps?:\/\/[^/\s]+\/[^/\s]+\/)[^\s?]+/gi, "$1<stream-key-redacted>")
    .replace(/([?&](?:sign|token|auth|expires|signature)=)[^&\s]+/gi, "$1<redacted>")
    .replace(/(stream[-_ ]?key\s*[:=]\s*)[^\s,;]+/gi, "$1<redacted>")
    .replace(/(signed[-_ ]?url\s*[:=]\s*)[^\s,;]+/gi, "$1<redacted>");
}

function itemRegex(item) {
  return new RegExp(`(^|\\n)\\s*(?:${item.id}|${escapeRegExp(item.label)})\\s*[:：-]\\s*(\\S[\\s\\S]*?)(?=\\n\\s*(?:${PRODUCTION_CHAIN_REQUIRED_ITEMS.map((i) => i.id).join("|")})\\s*[:：-]|$)`, "i");
}

function escapeRegExp(value) {
  return String(value).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function parseProductionChainSummaryJson(raw) {
  if (!raw.startsWith("{")) return null;
  let json;
  try {
    json = JSON.parse(raw);
  } catch {
    return null;
  }
  if (!json || json.environment !== PRODUCTION_CHAIN_ENVIRONMENT || !Array.isArray(json.items)) return null;

  const presentItems = [];
  const missingItems = [];
  for (const item of PRODUCTION_CHAIN_REQUIRED_ITEMS) {
    const row = json.items.find((candidate) => candidate?.id === item.id);
    const evidence = typeof row?.evidence === "string" ? row.evidence.trim() : "";
    if (row?.status === "PASS" && evidence) {
      presentItems.push({ ...item, evidence: chainRedact(evidence) });
    } else {
      missingItems.push(item);
    }
  }

  return {
    recognized: presentItems.length > 0,
    complete: missingItems.length === 0,
    presentItems,
    missingItems,
  };
}

export function parseProductionChainEvidenceText(text) {
  const raw = typeof text === "string" ? text.trim() : "";
  const jsonParsed = parseProductionChainSummaryJson(raw);
  if (jsonParsed) return jsonParsed;

  const presentItems = [];
  const missingItems = [];
  for (const item of PRODUCTION_CHAIN_REQUIRED_ITEMS) {
    const match = raw.match(itemRegex(item));
    if (match && String(match[2] || "").trim().length > 0) {
      presentItems.push({ ...item, evidence: chainRedact(match[2].trim()) });
    } else {
      missingItems.push(item);
    }
  }
  return {
    recognized: presentItems.length > 0,
    complete: missingItems.length === 0,
    presentItems,
    missingItems,
  };
}

export function evaluateProductionChainEvidence({ text, conclusion } = {}) {
  const requested = safeConclusion(conclusion);
  const parsed = parseProductionChainEvidenceText(text);
  const blockers = [];
  if (!parsed.complete) {
    blockers.push(`Production Chain 证据缺少 ${parsed.missingItems.length} 项:${parsed.missingItems.map((i) => i.label).join("、")}。`);
  }
  if (!parsed.recognized) {
    blockers.push("未识别到任何 Production Chain 证据项,请按 8 个 id 填写。");
  }
  const readyRequested = requested === "READY" || requested === "READY_WITH_WARNINGS";
  const allowed = requested === "BLOCKED" || (parsed.complete && parsed.recognized);
  return {
    ...parsed,
    requestedConclusion: requested,
    finalConclusion: allowed ? requested : "BLOCKED",
    allowed,
    blockers,
    warnings: [],
    error: !allowed && readyRequested ? `缺少 ${parsed.missingItems.length} 项 Production Chain 证据,不能选择 ${requested}。` : "",
  };
}

export function buildProductionChainArchivePayload({ operator, conclusion, evidenceText } = {}) {
  const text = typeof evidenceText === "string" ? evidenceText.trim() : "";
  if (!text) return { ok: false, error: "请先填写或粘贴 Production Chain 证据。" };
  const evaluation = evaluateProductionChainEvidence({ text, conclusion });
  if (!evaluation.allowed && evaluation.requestedConclusion !== "BLOCKED") {
    return { ok: false, error: evaluation.error, evaluation };
  }
  const safeOperator = chainRedact(operator || "") || "未填操作人";
  const safeText = chainRedact(text);
  const statusLines = PRODUCTION_CHAIN_REQUIRED_ITEMS.map((item, idx) => {
    const present = evaluation.presentItems.some((i) => i.id === item.id);
    return `${idx + 1}. [${present ? "PASS" : "MISSING"}] ${item.id} · ${item.label}`;
  }).join("\n");

  return {
    ok: true,
    evaluation,
    payload: {
      operator: safeOperator,
      environment: PRODUCTION_CHAIN_ENVIRONMENT,
      conclusion: evaluation.finalConclusion,
      ready: evaluation.finalConclusion === "READY",
      blockers: evaluation.blockers,
      warnings: evaluation.warnings,
      evidenceText: `${safeText}\n\nProduction Chain item summary:\n${statusLines}`,
    },
  };
}

function decisionToStatus(decision) {
  switch (decision) {
    case "accepted": return "accepted";
    case "rejected": return "rejected";
    case "needs_changes": return "needs_changes";
    case "pending":
    default: return "archived";
  }
}

function emptyResult(status) {
  return {
    status,
    ...STATUS_META[status],
    archiveId: null,
    archivedAt: null,
    operator: null,
    conclusion: null,
    ready: false,
    blockerCount: 0,
    warningCount: 0,
    reviewer: null,
    reviewDecision: null,
    reviewedAt: null,
    reviewNote: null,
    riskNote: null,
  };
}

export function buildProductionChainProvenance({ live = false, rows = [] } = {}) {
  if (!live) return emptyResult("unconfigured");
  const candidates = (Array.isArray(rows) ? rows : []).filter((r) => r && r.environment === PRODUCTION_CHAIN_ENVIRONMENT);
  if (candidates.length === 0) return emptyResult("missing");
  const latest = candidates.slice().sort((a, b) => {
    const at = String(b.archived_at ?? "").localeCompare(String(a.archived_at ?? ""));
    return at !== 0 ? at : String(b.id ?? "").localeCompare(String(a.id ?? ""));
  })[0];
  const decision = latest.review_decision || "pending";
  const status = decisionToStatus(decision);
  const conclusion = latest.conclusion || null;
  const riskNote =
    conclusion === "BLOCKED" && status === "accepted"
      ? "注意:该归档结论为 BLOCKED,即便审批 accepted,也不构成生产链路通过;仍需一次 8 项齐全的 READY 归档。"
      : null;
  return {
    status,
    ...STATUS_META[status],
    archiveId: latest.id ?? null,
    archivedAt: latest.archived_at ?? null,
    operator: latest.operator || null,
    conclusion,
    ready: Boolean(latest.ready),
    blockerCount: Number(latest.blocker_count) || 0,
    warningCount: Number(latest.warning_count) || 0,
    reviewer: latest.reviewer || null,
    reviewDecision: decision,
    reviewedAt: latest.reviewed_at || null,
    reviewNote: latest.review_note || null,
    riskNote,
  };
}
