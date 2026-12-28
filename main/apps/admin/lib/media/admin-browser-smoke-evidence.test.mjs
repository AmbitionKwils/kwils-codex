import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";

import {
  buildAdminBrowserSmokeEvidence,
  writeAdminBrowserSmokeEvidence,
} from "./admin-browser-smoke-evidence.mjs";

const FIXED_STARTED = "2026-07-02T12:00:00.000Z";
const FIXED_FINISHED = "2026-07-02T12:01:00.000Z";

test("production-env 缺 env 时生成 BLOCKED evidence,environment 固定为 production-browser-smoke", () => {
  const evidence = buildAdminBrowserSmokeEvidence({
    mode: "production-env",
    baseUrl: "",
    status: "BLOCKED",
    reason: "ADMIN_BROWSER_SMOKE_BASE_URL is required",
    startedAt: FIXED_STARTED,
    finishedAt: FIXED_FINISHED,
    pages: [],
  });

  assert.equal(evidence.summaryJson.mode, "production-env");
  assert.equal(evidence.summaryJson.status, "BLOCKED");
  assert.equal(evidence.summaryJson.environment, "production-browser-smoke");
  assert.equal(evidence.summaryJson.baseUrlKind, "unknown");
  assert.match(evidence.summaryMd, /ADMIN_BROWSER_SMOKE_BASE_URL is required/);
  assert.match(evidence.summaryMd, /Production Browser Smoke Evidence/);
});

test("fallback/live-local evidence 不伪装 production-browser-smoke", () => {
  const fallback = buildAdminBrowserSmokeEvidence({
    mode: "fallback",
    baseUrl: "http://localhost:3211",
    status: "PASS",
    startedAt: FIXED_STARTED,
    finishedAt: FIXED_FINISHED,
    pages: [{ path: "/admin/login", status: "PASS", required: ["管理后台登录"], forbidden: [], error: "" }],
  });
  const liveLocal = buildAdminBrowserSmokeEvidence({
    mode: "live-local",
    baseUrl: "http://localhost:3212",
    status: "PASS",
    startedAt: FIXED_STARTED,
    finishedAt: FIXED_FINISHED,
    pages: [],
  });

  assert.notEqual(fallback.summaryJson.environment, "production-browser-smoke");
  assert.notEqual(liveLocal.summaryJson.environment, "production-browser-smoke");
  assert.equal(fallback.summaryJson.baseUrlKind, "local");
  assert.equal(liveLocal.summaryJson.baseUrlKind, "local");
});

test("evidence 会脱敏密码、Bearer、sk key、x-admin-token 值", () => {
  const evidence = buildAdminBrowserSmokeEvidence({
    mode: "production-env",
    baseUrl: "https://admin.kwils.cn",
    status: "FAIL",
    reason: "password SuperSecret123! Authorization: Bearer verysecretbearertoken999 sk-supersecret123456 x-admin-token: abcdefghijklmnopqrstuvwxyz123456",
    startedAt: FIXED_STARTED,
    finishedAt: FIXED_FINISHED,
    secrets: ["SuperSecret123!"],
    pages: [
      {
        path: "/admin/media/config",
        status: "FAIL",
        required: ["运行环境"],
        forbidden: ["sk-"],
        error: "SuperSecret123! Bearer verysecretbearertoken999",
      },
    ],
  });
  const blob = `${evidence.summaryMd}\n${JSON.stringify(evidence.summaryJson)}`;

  assert.ok(!blob.includes("SuperSecret123!"));
  assert.ok(!blob.includes("verysecretbearertoken999"));
  assert.ok(!blob.includes("sk-supersecret123456"));
  assert.ok(!blob.includes("abcdefghijklmnopqrstuvwxyz123456"));
  assert.match(blob, /<redacted/);
});

test("writeAdminBrowserSmokeEvidence 写入 SUMMARY.md 和 SUMMARY.json", () => {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-smoke-evidence-test-"));
  try {
    const evidence = buildAdminBrowserSmokeEvidence({
      mode: "production-env",
      baseUrl: "https://admin.kwils.cn",
      status: "BLOCKED",
      reason: "blocked for test",
      startedAt: FIXED_STARTED,
      finishedAt: FIXED_FINISHED,
      pages: [],
    });
    const written = writeAdminBrowserSmokeEvidence(evidence, { rootDir: tmp, timestamp: "20260702T120000" });

    assert.equal(path.basename(written.dir), "20260702T120000");
    assert.ok(fs.existsSync(path.join(written.dir, "SUMMARY.md")));
    assert.ok(fs.existsSync(path.join(written.dir, "SUMMARY.json")));
    assert.equal(JSON.parse(fs.readFileSync(path.join(written.dir, "SUMMARY.json"), "utf8")).status, "BLOCKED");
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});
