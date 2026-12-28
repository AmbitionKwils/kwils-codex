import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";

import {
  createProductionChainRun,
  generateProductionChainSummary,
  redactProductionChainArtifact,
  resumeProductionChainRun,
} from "./production-chain-runner.mjs";
import { PRODUCTION_CHAIN_REQUIRED_ITEMS, evaluateProductionChainEvidence } from "./production-chain-evidence.mjs";

async function tmpRunsRoot() {
  return fs.mkdtemp(path.join(os.tmpdir(), "kwils-production-chain-"));
}

test("createProductionChainRun creates a timestamped run with 8 manual checklist items", async () => {
  const runsRoot = await tmpRunsRoot();
  const run = await createProductionChainRun({
    runsRoot,
    now: new Date("2026-07-03T00:00:00.000Z"),
    operator: "QA operator",
  });

  assert.match(run.runDir, /runs\/production-chain\/2026-07-03T00-00-00-000Z$/);
  assert.equal(run.summary.status, "BLOCKED");
  assert.equal(run.summary.items.length, PRODUCTION_CHAIN_REQUIRED_ITEMS.length);
  assert.deepEqual(run.summary.items.map((item) => item.id), PRODUCTION_CHAIN_REQUIRED_ITEMS.map((item) => item.id));
  assert.ok(run.markdown.includes("real-user-login"));
  assert.equal(evaluateProductionChainEvidence({ text: run.markdown, conclusion: "READY" }).allowed, false);
  assert.ok(run.markdown.includes("操作员: QA operator"));
});

test("generateProductionChainSummary classifies evidence files as PASS, MANUAL, or BLOCKED without allowing incomplete READY", async () => {
  const summary = await generateProductionChainSummary({
    operator: "QA",
    evidenceFiles: {
      "real-user-login": { name: "01-real-user-login.txt", content: "Logged in on QA device" },
      "live-ingest-issued": { name: "02-live-ingest-issued.txt", content: "BLOCKED: /live/ingest unavailable" },
    },
    now: new Date("2026-07-03T00:00:00.000Z"),
  });

  assert.equal(summary.status, "BLOCKED");
  assert.equal(summary.conclusion, "BLOCKED");
  assert.equal(summary.items.find((item) => item.id === "real-user-login").status, "PASS");
  assert.equal(summary.items.find((item) => item.id === "live-ingest-issued").status, "BLOCKED");
  assert.equal(summary.items.find((item) => item.id === "rtmp-srs-ingest").status, "MANUAL");
  assert.equal(summary.items.filter((item) => item.status === "PASS").length, 1);
});

test("redactProductionChainArtifact removes tokens, stream keys, signed URLs, credentials, and full device identifiers", () => {
  const redacted = redactProductionChainArtifact(
    "Authorization: Bearer abcdefghijk123456\n" +
      "rtmp://push.kwils.cn/live/stream-secret-abcdef1234567890?sign=secretSign123&token=secretToken456\n" +
      "signedUrl=https://oss.example.com/video.mp4?Expires=123&Signature=secret&OSSAccessKeyId=key\n" +
      "deviceId=00008110-001234567890801E\n" +
      "password=super-secret"
  );

  assert.ok(!redacted.includes("abcdefghijk123456"));
  assert.ok(!redacted.includes("stream-secret-abcdef1234567890"));
  assert.ok(!redacted.includes("secretSign123"));
  assert.ok(!redacted.includes("secretToken456"));
  assert.ok(!redacted.includes("00008110-001234567890801E"));
  assert.ok(!redacted.includes("super-secret"));
});

test("resumeProductionChainRun reads added evidence files and regenerates summaries", async () => {
  const runsRoot = await tmpRunsRoot();
  const run = await createProductionChainRun({
    runsRoot,
    now: new Date("2026-07-03T00:00:00.000Z"),
  });
  await fs.writeFile(path.join(run.runDir, "01-real-user-login.txt"), "real-user-login: app logged in");

  const resumed = await resumeProductionChainRun({ runDir: run.runDir, now: new Date("2026-07-03T00:05:00.000Z") });

  assert.equal(resumed.summary.items.find((item) => item.id === "real-user-login").status, "PASS");
  assert.equal(resumed.summary.items.find((item) => item.id === "operator-summary").status, "MANUAL");
  assert.ok(resumed.markdown.includes("real-user-login: app logged in"));
  assert.equal(evaluateProductionChainEvidence({ text: resumed.markdown, conclusion: "READY" }).allowed, false);
});
