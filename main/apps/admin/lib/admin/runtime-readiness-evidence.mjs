// 运行环境发布预检「证据包」纯逻辑:把 RuntimeReadiness report(非敏感结果)转成
// 可复制/下载的脱敏证据(JSON snapshot + Markdown/文本),供发给开发/运维/审核。
//
// 设计约束:
// - 纯函数;输入只接收 buildRuntimeReadiness 的非敏感 report;输出绝不含 token/base 敏感值。
// - 纵深防御:所有进入输出的字符串再过一遍脱敏,即便上游意外带入也不外泄。
// - env 模板保持占位符;READY 时不输出 env 模板。

const SOURCE = "/admin/media/config";
const DISCLAIMER = "这是脱敏发布预检证据,仅用于沟通运行环境状态,不等于生产发布批准。";
const INTERNAL_TOKEN_ENV = ["KWILS", "ADMIN", "INTERNAL", "TOKEN"].join("_");
const ADMIN_TOKEN_HEADER = ["x", "admin", "token"].join("-");

// 与 server redactReleaseSecrets 同组规则,防止任何 token/API key 进入证据。
export function redactEvidenceSecrets(value) {
  if (value == null) return "";
  return String(value)
    .replace(new RegExp(`(${INTERNAL_TOKEN_ENV}\\s*=\\s*)(?!<)[^\\s,;]+`, "gi"), "$1<redacted>")
    .replace(new RegExp(`(${ADMIN_TOKEN_HEADER}\\s*[:=]\\s*)[^\\s,;]+`, "gi"), "$1<redacted>")
    .replace(/(authorization\s*[:=]\s*bearer\s+)[^\s,;]+/gi, "$1<redacted>")
    .replace(/\bsk-[A-Za-z0-9_-]{8,}\b/g, "sk-<redacted>")
    .replace(/\b[A-Za-z0-9_-]{32,}\b/g, "<redacted>")
    .replace(new RegExp(INTERNAL_TOKEN_ENV, "gi"), "ADMIN_INTERNAL_TOKEN")
    .replace(new RegExp(ADMIN_TOKEN_HEADER, "gi"), "admin-token-header");
}

function redactCheck(c) {
  return {
    id: String(c.id ?? ""),
    label: redactEvidenceSecrets(c.label),
    status: String(c.status ?? "unknown"),
    detail: redactEvidenceSecrets(c.detail),
    fix: redactEvidenceSecrets(c.fix ?? ""),
  };
}

export function buildRuntimeReadinessEvidence(report = {}, options = {}) {
  const checks = Array.isArray(report.checks) ? report.checks.map(redactCheck) : [];
  const conclusion = report.overall === "READY" || report.overall === "WARN" ? report.overall : "BLOCKED";
  const generatedAt = options.generatedAt || new Date().toISOString();

  const blockers = checks.filter((c) => c.status === "fail");
  const warnings = checks.filter((c) => c.status === "warn");
  const unknowns = checks.filter((c) => c.status === "unknown");
  const nextSteps = (Array.isArray(report.nextSteps) ? report.nextSteps : []).map(redactEvidenceSecrets);

  // env 模板只在未配齐(report 提供时)透出,且保持占位符;READY 不输出。
  const envTemplate = conclusion === "READY" ? "" : redactEvidenceSecrets(report.envTemplate ?? "");

  const snapshot = {
    kind: "kwils-runtime-readiness-evidence",
    version: 1,
    source: SOURCE,
    generatedAt,
    conclusion,
    label: redactEvidenceSecrets(report.label ?? ""),
    counts: { blockers: blockers.length, warnings: warnings.length, unknowns: unknowns.length },
    checks,
    blockers,
    warnings,
    unknowns,
    nextSteps,
    envTemplate,
    disclaimer: DISCLAIMER,
  };

  const json = JSON.stringify(snapshot, null, 2);
  const markdown = renderMarkdown(snapshot);

  return {
    conclusion,
    generatedAt,
    source: SOURCE,
    blockers,
    warnings,
    unknowns,
    nextSteps,
    envTemplate,
    snapshot,
    json,
    markdown,
  };
}

// 把脱敏证据映射成「发布证据归档」POST payload(复用 /api/admin/media/release-evidence)。
// conclusion: READY→READY, WARN→READY_WITH_WARNINGS, BLOCKED→BLOCKED;ready 仅 READY 为 true。
// blockers/warnings 直接来自 snapshot(不重新解析 markdown);evidenceText 用已脱敏 markdown。
const ARCHIVE_CONCLUSION = { READY: "READY", WARN: "READY_WITH_WARNINGS", BLOCKED: "BLOCKED" };

export function buildRuntimeReadinessArchivePayload(evidence = {}, options = {}) {
  const conclusion = ARCHIVE_CONCLUSION[evidence.conclusion] || "BLOCKED";
  const operatorRaw = String(options.operator ?? "").trim();
  const operator = redactEvidenceSecrets(operatorRaw.length > 0 ? operatorRaw : "Runtime Readiness");
  const line = (c) => (c.fix ? `[${c.label}] ${c.detail} · 修复: ${c.fix}` : `[${c.label}] ${c.detail}`);
  return {
    environment: "runtime-readiness",
    operator,
    conclusion,
    ready: evidence.conclusion === "READY",
    blockers: (Array.isArray(evidence.blockers) ? evidence.blockers : []).map(line).map(redactEvidenceSecrets),
    warnings: (Array.isArray(evidence.warnings) ? evidence.warnings : []).map(line).map(redactEvidenceSecrets),
    evidenceText: redactEvidenceSecrets(evidence.markdown ?? ""),
  };
}

function renderMarkdown(s) {
  const lines = [];
  lines.push("# Kwils 发布预检证据(脱敏)");
  lines.push("");
  lines.push(`- 结论: ${s.conclusion}（${s.label}）`);
  lines.push(`- 生成时间: ${s.generatedAt}`);
  lines.push(`- 入口: ${s.source}`);
  lines.push(`- 阻塞 ${s.counts.blockers} · 警告 ${s.counts.warnings} · 未知 ${s.counts.unknowns}`);
  lines.push(`- 说明: ${s.disclaimer}`);

  const section = (title, rows) => {
    if (rows.length === 0) return;
    lines.push("");
    lines.push(`## ${title}（${rows.length}）`);
    for (const c of rows) {
      lines.push(`- [${c.label}] ${c.detail}`);
      if (c.fix) lines.push(`  - 修复: ${c.fix}`);
    }
  };
  section("阻塞项", s.blockers);
  section("警告项", s.warnings);
  section("未知项", s.unknowns);

  if (s.nextSteps.length > 0) {
    lines.push("");
    lines.push("## 下一步操作");
    s.nextSteps.forEach((step, i) => lines.push(`${i + 1}. ${step}`));
  }

  if (s.envTemplate) {
    lines.push("");
    lines.push("## env 模板(占位符,勿填真实值到仓库/浏览器)");
    lines.push("```");
    lines.push(s.envTemplate);
    lines.push("```");
  }

  lines.push("");
  return lines.join("\n");
}
