import { redactSecrets } from "./media-release-evidence.mjs";
import { redactSmokeEvidenceSecrets } from "./smoke-evidence-redaction.mjs";

export const PRODUCTION_SMOKE_ENVIRONMENT = "production-browser-smoke";

const VALID_CONCLUSIONS = new Set(["READY", "READY_WITH_WARNINGS", "BLOCKED"]);

function safeConclusion(value) {
  return VALID_CONCLUSIONS.has(value) ? value : "BLOCKED";
}

function parseJson(raw) {
  try {
    const parsed = JSON.parse(raw);
    if (parsed && parsed.title === "Production Browser Smoke Evidence") return parsed;
    if (parsed && parsed.environment === PRODUCTION_SMOKE_ENVIRONMENT) return parsed;
  } catch {
    return null;
  }
  return null;
}

function parseMarkdown(raw) {
  if (!raw.includes("Production Browser Smoke Evidence")) return null;
  const pick = (label) => {
    const m = raw.match(new RegExp(`^- ${label}:\\s*(.+)$`, "mi"));
    return m ? m[1].trim() : "";
  };
  return {
    title: "Production Browser Smoke Evidence",
    mode: pick("Mode"),
    environment: pick("Environment"),
    baseUrlKind: pick("Base URL kind"),
    status: pick("Status"),
    reason: pick("Reason"),
    pages: [],
  };
}

export function parseProductionSmokeEvidence(text) {
  const raw = typeof text === "string" ? text.trim() : "";
  if (!raw) {
    return {
      recognized: false,
      mode: "",
      environment: "",
      status: "",
      baseUrlKind: "",
      pageCount: 0,
      passCount: 0,
      blockedOrFailCount: 0,
      reason: "",
    };
  }
  const parsed = parseJson(raw) || parseMarkdown(raw);
  if (!parsed) {
    return {
      recognized: false,
      mode: "",
      environment: "",
      status: "",
      baseUrlKind: "",
      pageCount: 0,
      passCount: 0,
      blockedOrFailCount: 0,
      reason: "",
    };
  }
  const pages = Array.isArray(parsed.pages) ? parsed.pages : [];
  const passCount = pages.filter((p) => p?.status === "PASS").length;
  const blockedOrFailCount = pages.filter((p) => p?.status === "BLOCKED" || p?.status === "FAIL").length;
  return {
    recognized: true,
    mode: String(parsed.mode || ""),
    environment: String(parsed.environment || ""),
    status: String(parsed.status || ""),
    baseUrlKind: String(parsed.baseUrlKind || ""),
    pageCount: pages.length,
    passCount,
    blockedOrFailCount,
    reason: redactSmokeEvidenceSecrets(parsed.reason || ""),
  };
}

function blockersFor(parsed) {
  const blockers = [];
  if (parsed.mode !== "production-env") blockers.push("Production smoke summary 不是 production-env 模式,不能作为生产浏览器证据 READY。");
  if (parsed.environment !== PRODUCTION_SMOKE_ENVIRONMENT) blockers.push("Production smoke summary 的 environment 不是 production-browser-smoke。");
  if (parsed.status !== "PASS") blockers.push(`Production smoke summary 状态为 ${parsed.status || "UNKNOWN"},只能按 BLOCKED 留痕。`);
  if (parsed.blockedOrFailCount > 0) blockers.push(`Production smoke summary 含 ${parsed.blockedOrFailCount} 个 BLOCKED/FAIL 页面结果。`);
  return blockers;
}

export function buildProductionSmokeArchivePayload({ operator, conclusion, summaryText } = {}) {
  const text = typeof summaryText === "string" ? summaryText.trim() : "";
  if (!text) return { ok: false, error: "请先粘贴 Production Browser Smoke 的 SUMMARY.md 或 SUMMARY.json 内容。" };

  const parsed = parseProductionSmokeEvidence(text);
  if (!parsed.recognized) return { ok: false, error: "粘贴内容不是 Production Browser Smoke 的 SUMMARY.md / SUMMARY.json。" };

  const blockers = blockersFor(parsed);
  const requested = safeConclusion(conclusion);
  const finalConclusion = blockers.length > 0 ? "BLOCKED" : requested;
  const warnings = parsed.pageCount === 0 && parsed.status === "PASS" ? ["Summary 没有页面明细,建议复核 browser-smoke 输出。"] : [];
  const safeText = redactSecrets(redactSmokeEvidenceSecrets(text));
  const safeOperator = redactSecrets(redactSmokeEvidenceSecrets(operator || "")) || "未填操作人";
  const summaryLine = [
    `mode=${parsed.mode || "unknown"}`,
    `status=${parsed.status || "unknown"}`,
    `pages=${parsed.pageCount}`,
    `pass=${parsed.passCount}`,
    `blockedOrFail=${parsed.blockedOrFailCount}`,
  ].join("; ");

  return {
    ok: true,
    parsed,
    payload: {
      operator: safeOperator,
      environment: PRODUCTION_SMOKE_ENVIRONMENT,
      conclusion: finalConclusion,
      ready: finalConclusion === "READY",
      blockers,
      warnings,
      evidenceText: `${safeText}\n\nProduction smoke import summary: ${summaryLine}`,
    },
  };
}
