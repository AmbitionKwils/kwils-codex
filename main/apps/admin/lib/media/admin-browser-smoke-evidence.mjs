import fs from "node:fs";
import path from "node:path";

import { redactSmokeEvidenceSecrets } from "./smoke-evidence-redaction.mjs";

const PRODUCTION_ENVIRONMENT = "production-browser-smoke";

function compactIsoForPath(iso) {
  return String(iso || new Date().toISOString()).replace(/[-:]/g, "").replace(/\.\d{3}Z$/, "Z");
}

function classifyBaseUrl(mode, baseUrl) {
  const raw = String(baseUrl || "");
  if (!raw) return "unknown";
  if (/^https:\/\/localhost(?::|\/|$)/.test(raw) || /^https:\/\/127\.0\.0\.1(?::|\/|$)/.test(raw)) return "local";
  if (/^http:\/\/localhost(?::|\/|$)/.test(raw) || /^http:\/\/127\.0\.0\.1(?::|\/|$)/.test(raw)) return "local";
  if (mode === "production-env" && /^https:\/\//.test(raw)) return "production-looking";
  return "unknown";
}

export { redactSmokeEvidenceSecrets };

function sanitizePages(pages, secrets) {
  return (Array.isArray(pages) ? pages : []).map((page) => ({
    path: redactSmokeEvidenceSecrets(page?.path ?? "", secrets),
    status: page?.status === "PASS" || page?.status === "BLOCKED" || page?.status === "FAIL" ? page.status : "FAIL",
    required: Array.isArray(page?.required) ? page.required.map((v) => redactSmokeEvidenceSecrets(v, secrets)) : [],
    forbidden: Array.isArray(page?.forbidden) ? page.forbidden.map((v) => redactSmokeEvidenceSecrets(v, secrets)) : [],
    error: redactSmokeEvidenceSecrets(page?.error ?? "", secrets),
  }));
}

export function buildAdminBrowserSmokeEvidence(input = {}) {
  const mode = input.mode === "live-local" || input.mode === "production-env" ? input.mode : "fallback";
  const secrets = Array.isArray(input.secrets) ? input.secrets : [];
  const status = input.status === "PASS" || input.status === "FAIL" ? input.status : "BLOCKED";
  const pages = sanitizePages(input.pages, secrets);
  const reason = redactSmokeEvidenceSecrets(input.reason ?? "", secrets);
  const startedAt = input.startedAt || new Date().toISOString();
  const finishedAt = input.finishedAt || new Date().toISOString();
  const environment = mode === "production-env" ? PRODUCTION_ENVIRONMENT : `${mode}-admin-browser-smoke`;
  const baseUrlKind = classifyBaseUrl(mode, input.baseUrl);
  const summaryJson = {
    schemaVersion: 1,
    title: "Production Browser Smoke Evidence",
    mode,
    environment,
    baseUrlKind,
    startedAt,
    finishedAt,
    status,
    reason,
    pages,
    redaction: {
      passwordPersisted: false,
      tokenPersisted: false,
      cookiePersisted: false,
      note: "Password, token, Authorization, x-admin-token, sk-* and JWT-shaped values are redacted before writing evidence.",
    },
  };

  const lines = [
    "# Production Browser Smoke Evidence",
    "",
    `- Mode: ${summaryJson.mode}`,
    `- Environment: ${summaryJson.environment}`,
    `- Base URL kind: ${summaryJson.baseUrlKind}`,
    `- Status: ${summaryJson.status}`,
    `- Started: ${summaryJson.startedAt}`,
    `- Finished: ${summaryJson.finishedAt}`,
    `- Reason: ${summaryJson.reason || "(none)"}`,
    "",
    "## Pages",
    "",
  ];

  if (pages.length === 0) {
    lines.push("- No browser pages were visited.");
  } else {
    for (const page of pages) {
      lines.push(`- ${page.status} ${page.path}`);
      if (page.error) lines.push(`  - Error: ${page.error}`);
    }
  }

  lines.push(
    "",
    "## Redaction",
    "",
    "- Passwords, cookies, tokens, Authorization headers, x-admin-token values, sk-* values and JWT-shaped values are not persisted.",
    "- This artifact is release evidence only. It does not approve release and does not replace Field QA accepted evidence."
  );

  return { summaryJson, summaryMd: lines.join("\n") };
}

export function writeAdminBrowserSmokeEvidence(evidence, options = {}) {
  const rootDir = options.rootDir || path.resolve(process.cwd(), "..", "..", "runs", "admin-browser-smoke");
  const timestamp = options.timestamp || compactIsoForPath(evidence?.summaryJson?.finishedAt);
  const dir = path.join(rootDir, timestamp);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, "SUMMARY.md"), `${evidence.summaryMd}\n`);
  fs.writeFileSync(path.join(dir, "SUMMARY.json"), `${JSON.stringify(evidence.summaryJson, null, 2)}\n`);
  return { dir, summaryMdPath: path.join(dir, "SUMMARY.md"), summaryJsonPath: path.join(dir, "SUMMARY.json") };
}
