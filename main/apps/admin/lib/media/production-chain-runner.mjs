import fs from "node:fs/promises";
import path from "node:path";

import { PRODUCTION_CHAIN_ENVIRONMENT, PRODUCTION_CHAIN_REQUIRED_ITEMS } from "./production-chain-evidence.mjs";
import { redactSecrets } from "./media-release-evidence.mjs";
import { redactSmokeEvidenceSecrets } from "./smoke-evidence-redaction.mjs";

const STATUS_VALUES = new Set(["PASS", "MANUAL", "BLOCKED"]);

function safeTimestamp(now = new Date()) {
  return new Date(now).toISOString().replace(/[:.]/g, "-");
}

function normalizeStatus(value) {
  return STATUS_VALUES.has(value) ? value : "MANUAL";
}

function statusFromContent(content) {
  const text = String(content || "").trim();
  if (!text) return "MANUAL";
  if (/^\s*BLOCKED\b\s*[:：-]?/i.test(text) || /^\s*status\s*[:=]\s*BLOCKED\b/im.test(text)) return "BLOCKED";
  if (/^\s*MANUAL\b\s*[:：-]?/i.test(text) || /^\s*status\s*[:=]\s*MANUAL\b/im.test(text)) return "MANUAL";
  return "PASS";
}

export function redactProductionChainArtifact(value) {
  return redactSmokeEvidenceSecrets(redactSecrets(value))
    .replace(/(rtmps?:\/\/[^/\s]+\/[^/\s]+\/)[^\s?]+/gi, "$1<stream-key-redacted>")
    .replace(/([?&](?:sign|token|auth|expires|signature|ossaccesskeyid)=)[^&\s)]+/gi, "$1<redacted>")
    .replace(/((?:stream[-_ ]?key|signed[-_ ]?url|device[-_ ]?id|password|secret)\s*[:=]\s*)[^\s,;]+/gi, "$1<redacted>")
    .replace(/\b[0-9A-F]{8}-[0-9A-F]{16,}\b/gi, "<device-id-redacted>");
}

function evidenceForItem(item, evidenceFiles = {}) {
  const provided = evidenceFiles[item.id];
  const raw = typeof provided === "string" ? provided : provided?.content;
  const evidence = redactProductionChainArtifact(raw || "").trim();
  const status = statusFromContent(evidence);
  return {
    ...item,
    status: normalizeStatus(status),
    fileName: provided?.name || item.file,
    evidence,
  };
}

function blockersFor(items) {
  const manualItems = items.filter((item) => item.status === "MANUAL");
  const blockedItems = items.filter((item) => item.status === "BLOCKED");
  return [
    ...blockedItems.map((item) => `${item.id}: evidence file is marked BLOCKED.`),
    ...(manualItems.length > 0 ? [`${manualItems.length} production-chain evidence item(s) still require manual files.`] : []),
  ];
}

function adminEvidenceBlock(items) {
  const passItems = items.filter((item) => item.status === "PASS");
  if (passItems.length === 0) {
    return [
      "No PASS evidence items yet.",
      "Paste this SUMMARY.md into the admin panel only as BLOCKED evidence until all 8 required files are PASS.",
    ].join("\n");
  }
  return passItems.map((item) => `${item.id}: ${item.evidence}`).join("\n");
}

function markdownForSummary(summary) {
  const checklist = summary.items.map((item, index) => {
    const fileLine = `  - expected file: ${item.fileName}`;
    const captureLine = `  - capture: ${item.capture}`;
    const acceptanceLine = `  - acceptance: ${item.acceptance}`;
    const evidenceLine = item.evidence ? `  - evidence: ${item.evidence}` : "  - evidence: MANUAL REQUIRED";
    return `${index + 1}. [${item.status}] ${item.id} · ${item.label}\n${fileLine}\n${captureLine}\n${acceptanceLine}\n${evidenceLine}`;
  });
  return [
    "# Kwils Production Chain QA Summary",
    "",
    `- Environment: ${summary.environment}`,
    `- Generated at: ${summary.generatedAt}`,
    `- 操作员: ${summary.operator || "待填写"}`,
    `- Status: ${summary.status}`,
    `- Conclusion: ${summary.conclusion}`,
    `- Ready: ${summary.ready ? "true" : "false"}`,
    "",
    "## Admin Import Evidence",
    "",
    adminEvidenceBlock(summary.items),
    "",
    "## Required Checklist",
    "",
    ...checklist,
    "",
    "## Blockers",
    "",
    ...(summary.blockers.length > 0 ? summary.blockers.map((item) => `- ${item}`) : ["- None"]),
    "",
    "## Operator Instructions",
    "",
    "- Put screenshots or text evidence in this run folder using the expected file names.",
    "- Re-run the command with `--resume <runDir>` after adding files.",
    "- Do not paste stream keys, signed URLs, tokens, passwords, or full device identifiers.",
    "- The admin panel must remain BLOCKED until all 8 items are PASS.",
    "",
  ].join("\n");
}

async function writeSummaryFiles(runDir, summary, markdown) {
  await fs.mkdir(runDir, { recursive: true });
  await fs.writeFile(path.join(runDir, "SUMMARY.json"), `${JSON.stringify(summary, null, 2)}\n`);
  await fs.writeFile(path.join(runDir, "SUMMARY.md"), markdown);
}

export async function generateProductionChainSummary({
  evidenceFiles = {},
  generatedAt,
  now = new Date(),
  operator = "待填写",
} = {}) {
  const safeOperator = redactProductionChainArtifact(operator) || "待填写";
  const safeGeneratedAt = redactProductionChainArtifact(generatedAt || new Date(now).toISOString());
  const items = PRODUCTION_CHAIN_REQUIRED_ITEMS.map((item) => evidenceForItem(item, evidenceFiles));
  const blockers = blockersFor(items);
  const ready = items.every((item) => item.status === "PASS");
  const status = ready ? "PASS" : "BLOCKED";
  return {
    title: "Kwils Production Chain QA Summary",
    environment: PRODUCTION_CHAIN_ENVIRONMENT,
    generatedAt: safeGeneratedAt,
    operator: safeOperator,
    status,
    conclusion: ready ? "READY" : "BLOCKED",
    ready,
    items,
    blockers,
    warnings: [],
  };
}

export async function createProductionChainRun({
  runsRoot = process.cwd(),
  now = new Date(),
  operator = "待填写",
} = {}) {
  const runDir = path.join(runsRoot, "runs", "production-chain", safeTimestamp(now));
  const summary = await generateProductionChainSummary({ now, operator });
  const markdown = markdownForSummary(summary);
  await writeSummaryFiles(runDir, summary, markdown);
  return { runDir, summary, markdown };
}

function itemForFile(fileName) {
  const lower = fileName.toLowerCase();
  return PRODUCTION_CHAIN_REQUIRED_ITEMS.find((item, index) => {
    const prefix = String(index + 1).padStart(2, "0");
    return lower.includes(item.id.toLowerCase()) || lower.startsWith(`${prefix}-`);
  });
}

async function readEvidenceFiles(runDir) {
  const entries = await fs.readdir(runDir, { withFileTypes: true });
  const evidenceFiles = {};
  for (const entry of entries) {
    if (!entry.isFile()) continue;
    if (/^SUMMARY\.(?:md|json)$/i.test(entry.name)) continue;
    const item = itemForFile(entry.name);
    if (!item) continue;
    const content = await fs.readFile(path.join(runDir, entry.name), "utf8").catch(() => "");
    evidenceFiles[item.id] = { name: entry.name, content };
  }
  return evidenceFiles;
}

export async function resumeProductionChainRun({
  runDir,
  now = new Date(),
  operator = "待填写",
} = {}) {
  if (!runDir) throw new Error("runDir is required for resume.");
  const evidenceFiles = await readEvidenceFiles(runDir);
  const summary = await generateProductionChainSummary({ evidenceFiles, now, operator });
  const markdown = markdownForSummary(summary);
  await writeSummaryFiles(runDir, summary, markdown);
  return { runDir, summary, markdown };
}
