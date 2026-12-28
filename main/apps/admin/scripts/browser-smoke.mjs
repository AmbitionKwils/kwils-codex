import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  buildAdminBrowserSmokeEvidence,
  writeAdminBrowserSmokeEvidence,
} from "../lib/media/admin-browser-smoke-evidence.mjs";

// Admin 浏览器级 smoke(真实 Chromium)。三种模式:
//   fallback   (默认):后端 env 置空,验证"未配置诚实降级"页面渲染。
//   live-local        :额外启动本地 Node server(fake 内部令牌 + 临时 SQLite,不接真实云/OSS),
//                       验证 admin 从 fallback 走到 local live Node 路径,且仍不泄露 token。
//   production-env    :不启动本地服务,只访问显式传入的已部署 admin URL,验证真实环境没有
//                       演示数据降级/密钥泄露。缺 URL 或登录凭据时直接 BLOCKED。
// 三种模式共用同一套页面健康/泄露断言框架,不另造系统。

function parseMode() {
  const idx = process.argv.indexOf("--mode");
  const m = idx >= 0 ? process.argv[idx + 1] : process.env.ADMIN_BROWSER_SMOKE_MODE || "fallback";
  if (m !== "fallback" && m !== "live-local" && m !== "production-env") throw new Error(`unknown mode: ${m}`);
  return m;
}
const MODE = parseMode();
const OPEN_SUMMARY = process.argv.includes("--open-summary");
const startedAt = new Date().toISOString();

const port = Number(process.env.ADMIN_BROWSER_SMOKE_PORT || (MODE === "live-local" ? 3212 : 3211));
const nodePort = Number(process.env.ADMIN_BROWSER_SMOKE_NODE_PORT || 8799);
function normalizeBaseUrl(raw) {
  return String(raw || "").replace(/\/+$/, "");
}
const productionBaseUrl = normalizeBaseUrl(process.env.ADMIN_BROWSER_SMOKE_BASE_URL);
const baseUrl = MODE === "production-env" ? productionBaseUrl : `http://localhost:${port}`;
const nodeBaseUrl = `http://127.0.0.1:${nodePort}`;
const productionEmail = process.env.ADMIN_BROWSER_SMOKE_EMAIL || "";
const productionPassword = process.env.ADMIN_BROWSER_SMOKE_PASSWORD || "";

const INTERNAL_TOKEN_ENV = ["KWILS", "ADMIN", "INTERNAL", "TOKEN"].join("_");
const ADMIN_TOKEN_HEADER = ["x", "admin", "token"].join("-");
const OLD_RELAY_COPY = ["云中继暂不可用", "(服务器待上线)"].join("");
// 测试专用 fake 内部令牌(绝非真实 secret);任何日志输出前都会被 redact,不打印到控制台。
const FAKE_INTERNAL_TOKEN = "live-local-smoke-fake-internal-token";

const FORBIDDEN_DOM = [
  "Ma" + "vis",
  "ma" + "vis",
  "Ask " + "Ma" + "vis",
  ["KIN", "ETIC"].join(""),
  ["Ki", "netic", " Cat"].join(""),
  ["COMMAND", " CENTER"].join(""),
  ["Command", " Center"].join(""),
  "3D 多" + "智能体",
  OLD_RELAY_COPY,
  INTERNAL_TOKEN_ENV,
  ADMIN_TOKEN_HEADER,
  ["Authorization", " Bearer"].join(":"),
  "sk-",
  FAKE_INTERNAL_TOKEN,
];

// 媒体列表页:fallback → 演示数据(未连后端)+ mock 行;live-local → 实时数据 + 空表(DB 空,无假数据)。
const MEDIA_LIST_PAGES = [
  { path: "/admin/media/recordings", heading: "录像记录", empty: "还没有录像记录" },
  { path: "/admin/media/ai-jobs", heading: "AI 剪辑任务", empty: "还没有 AI 任务" },
  { path: "/admin/media/failed-jobs", heading: "失败任务工作台", empty: "没有失败任务" },
  { path: "/admin/media/assets", heading: "媒体资产", empty: "还没有媒体资产" },
];

function mediaListChecks(mode) {
  return MEDIA_LIST_PAGES.map((p) => {
    if (mode === "live-local") {
      return { path: p.path, required: [p.heading, "实时数据", p.empty], honest: [], forbidden: ["演示数据(未连后端)"] };
    }
    const required = [p.heading, "演示数据(未连后端)"];
    // fallback 的 recordings 有 mock 行:「云端视频」列与「未入云」诚实状态必须可见,
    // 防止该列被 mapper / 页面回归悄悄丢掉(live-local 是空表,不渲染表头,不在此断言)。
    if (p.path === "/admin/media/recordings") required.push("云端视频", "未入云");
    return { path: p.path, required, honest: [], forbidden: ["实时数据"] };
  });
}

const PAGE_CHECKS = MODE === "live-local"
  ? [
      { path: "/admin/login", required: ["管理后台登录", "开发测试账号"], honest: [], forbidden: [] },
      {
        path: "/admin/media/config",
        // 已连本地 live Node:Runtime Readiness 显示已连接;证据操作区在;Live Relay 不能假 READY。
        required: ["运行环境与发布预检(Runtime Readiness)", "已成功连接 Node 后端", "Live Relay Readiness", "复制证据文本"],
        honest: ["未显式配置", "BLOCKED", "不视为可用"],
        forbidden: [],
      },
      {
        path: "/admin/release-check",
        required: ["发布结论(RC Overall)", "运行环境证据(Runtime Readiness Evidence)", "发布操作台", "7 项真机 Field QA 证据", "Production Smoke Evidence", "Production Chain Evidence", "Release Reviewer Pack", "复制 Markdown", "下载 JSON"],
        // live backend 但 DB 空:无 accepted 证据 → 不可发布 + provenance 未归档/missing;
        // cockpit 的 7 项在无归档时应为 missing(不能假装已放);Production Smoke 同理未归档。
        honest: ["未归档", "missing", "不可发布"],
        forbidden: ["已接受(accepted)"],
      },
      {
        path: "/admin/media/dashboard",
        required: ["发布证据", "Field QA 证据导入", "device-field-qa", "Production Chain Evidence", "归档为 Production Chain Evidence", "归档为 Field QA 证据", "7 项人工证据具体指什么?"],
        honest: ["最近归档记录", "accepted evidence required", "missing"],
        forbidden: [],
      },
      ...mediaListChecks("live-local"),
    ]
  : [
      { path: "/admin/login", required: ["管理后台登录", "开发测试账号"], honest: [], forbidden: [] },
      {
        path: "/admin/media/config",
        required: ["运行环境与发布预检(Runtime Readiness)", "Live Relay Readiness", "复制证据文本", "归档预检证据"],
        honest: ["BLOCKED", "未配置", "后台未连真实 Node"],
        forbidden: [],
      },
      {
        path: "/admin/release-check",
        required: ["发布结论(RC Overall)", "运行环境证据(Runtime Readiness Evidence)", "不可发布", "发布操作台", "7 项真机 Field QA 证据", "Production Smoke Evidence", "Production Chain Evidence", "Release Reviewer Pack", "复制 Markdown", "下载 JSON"],
        honest: ["后端未配置", "missing", "不单独决定发布门禁"],
        forbidden: [],
      },
      {
        path: "/admin/media/dashboard",
        required: ["发布证据", "本机草稿", "accepted evidence required", "Field QA 证据导入", "device-field-qa", "Production Chain Evidence", "归档为 Production Chain Evidence", "7 项人工证据具体指什么?"],
        honest: ["演示数据", "missing", "未配置"],
        forbidden: [],
      },
      ...mediaListChecks("fallback"),
    ];

const PRODUCTION_PAGE_CHECKS = [
  { path: "/admin/login", required: ["管理后台登录"], honest: [], forbidden: [] },
  {
    path: "/admin/media/config",
    required: ["运行环境与发布预检(Runtime Readiness)", "Live Relay Readiness", "复制证据文本"],
    honest: ["已成功连接 Node 后端"],
    forbidden: ["后台未连真实 Node", "演示数据(未连后端)"],
  },
  {
    path: "/admin/release-check",
    required: ["发布结论(RC Overall)", "运行环境证据(Runtime Readiness Evidence)", "发布操作台", "7 项真机 Field QA 证据", "Production Smoke Evidence", "Production Chain Evidence", "Release Reviewer Pack", "复制 Markdown", "下载 JSON"],
    honest: [],
    forbidden: ["后端未配置,无法读取运行环境归档状态"],
  },
  {
    path: "/admin/media/dashboard",
    required: ["发布证据", "Field QA 证据导入", "device-field-qa", "Production Chain Evidence", "归档为 Production Chain Evidence", "7 项人工证据具体指什么?"],
    honest: ["accepted evidence required"],
    forbidden: ["演示数据(未连后端)"],
  },
  ...MEDIA_LIST_PAGES.map((p) => ({
    path: p.path,
    required: [p.heading, "实时数据"],
    honest: [p.empty],
    forbidden: ["演示数据(未连后端)"],
  })),
];

function redact(s) {
  return String(s)
    .split(FAKE_INTERNAL_TOKEN).join("<redacted>")
    .split(productionPassword).join(productionPassword ? "<redacted>" : "");
}

function evidenceRoot() {
  return fileURLToPath(new URL("../../../runs/admin-browser-smoke", import.meta.url));
}

function writeEvidence({ status, reason = "", pages = [] }) {
  const evidence = buildAdminBrowserSmokeEvidence({
    mode: MODE,
    baseUrl,
    status,
    reason,
    startedAt,
    finishedAt: new Date().toISOString(),
    pages,
    secrets: [productionPassword, FAKE_INTERNAL_TOKEN],
  });
  const written = writeAdminBrowserSmokeEvidence(evidence, { rootDir: evidenceRoot() });
  console.error(`admin browser smoke evidence: ${written.summaryMdPath}`);
  if (OPEN_SUMMARY) {
    spawn("open", [written.summaryMdPath], { stdio: "ignore", detached: true }).unref();
    spawn("open", [written.dir], { stdio: "ignore", detached: true }).unref();
  }
  return written;
}

async function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function waitForHttp(url, child, label) {
  const deadline = Date.now() + 60_000;
  let lastError = "";
  while (Date.now() < deadline) {
    if (child && child.exitCode !== null) throw new Error(`${label} exited early with code ${child.exitCode}`);
    try {
      const res = await fetch(url, { redirect: "manual" });
      if (res.status >= 200 && res.status < 500) return;
      lastError = `HTTP ${res.status}`;
    } catch (error) {
      lastError = error instanceof Error ? error.message : String(error);
    }
    await sleep(700);
  }
  throw new Error(`${label} did not become ready: ${lastError}`);
}

async function pageText(page) {
  await page.waitForLoadState("networkidle").catch(() => undefined);
  return page.locator("body").innerText({ timeout: 10_000 });
}

async function assertHealthyPage(page, check, text, html) {
  const path0 = check.path;
  const minTextLength = path0 === "/admin/login" ? 30 : 80;
  assert.ok(text.length > minTextLength, `${path0} rendered too little text`);
  for (const bad of ["Application error", "Internal Server Error", "Unhandled Runtime Error", "NEXT_REDIRECT"]) {
    assert.ok(!text.includes(bad), `${path0} contains runtime failure marker: ${bad}`);
    assert.ok(!html.includes(bad), `${path0} HTML contains runtime failure marker: ${bad}`);
  }
  for (const bad of [...FORBIDDEN_DOM, ...(check.forbidden || [])]) {
    assert.ok(!text.includes(bad), `${path0} body exposes forbidden marker: ${bad}`);
    assert.ok(!html.includes(bad), `${path0} HTML exposes forbidden marker: ${bad}`);
  }
  // 真实 JWT 以 base64url 编码的 {"alg":...} 头开头(恒为 "eyJ");用前缀精确匹配,
  // 避免把本地 host(如 127.0.0.1:8799)误判成 JWT。
  assert.ok(!/\beyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}/.test(text), `${path0} body looks like it exposes a JWT`);
  assert.ok(!/\beyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}/.test(html), `${path0} HTML looks like it exposes a JWT`);
}

function makeRing() {
  const logs = [];
  const sink = (chunk) => { logs.push(String(chunk)); if (logs.length > 80) logs.shift(); };
  return { logs, sink };
}

async function main() {
  const { chromium } = await import("playwright");
  const adminRoot = fileURLToPath(new URL("..", import.meta.url));
  const serverRoot = path.resolve(adminRoot, "..", "..", "server");
  const nextBin = fileURLToPath(new URL("../node_modules/.bin/next", import.meta.url));

  let nodeServer;
  let nodeDataDir;
  const nodeRing = makeRing();

  if (MODE === "production-env") {
    if (!productionBaseUrl) {
      writeEvidence({ status: "BLOCKED", reason: "ADMIN_BROWSER_SMOKE_BASE_URL is required" });
      console.error("admin browser smoke BLOCKED (mode=production-env): ADMIN_BROWSER_SMOKE_BASE_URL is required");
      process.exit(2);
    }
    if (!productionEmail || !productionPassword) {
      writeEvidence({ status: "BLOCKED", reason: "ADMIN_BROWSER_SMOKE_EMAIL and ADMIN_BROWSER_SMOKE_PASSWORD are required" });
      console.error("admin browser smoke BLOCKED (mode=production-env): ADMIN_BROWSER_SMOKE_EMAIL and ADMIN_BROWSER_SMOKE_PASSWORD are required");
      process.exit(2);
    }
    if (!/^https:\/\//.test(productionBaseUrl)) {
      writeEvidence({ status: "BLOCKED", reason: "ADMIN_BROWSER_SMOKE_BASE_URL must use https://" });
      console.error("admin browser smoke BLOCKED (mode=production-env): ADMIN_BROWSER_SMOKE_BASE_URL must use https://");
      process.exit(2);
    }
  }

  // live-local:先起本地 Node server(fake 令牌 + 临时 SQLite,不接 OSS/真实云)。
  if (MODE === "live-local") {
    nodeDataDir = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-live-local-smoke-"));
    nodeServer = spawn(process.execPath, ["--import", "tsx", "src/index.ts"], {
      cwd: serverRoot,
      env: {
        ...process.env,
        NODE_ENV: "development",
        PORT: String(nodePort),
        KWILS_DATA_DIR: nodeDataDir,
        [INTERNAL_TOKEN_ENV]: FAKE_INTERNAL_TOKEN,
        PUBLIC_RTMP_HOST: "", // 让 Live Relay readiness 诚实 BLOCKED(默认 host 风险)
      },
      stdio: ["ignore", "pipe", "pipe"],
    });
    for (const stream of [nodeServer.stdout, nodeServer.stderr]) stream.on("data", nodeRing.sink);
    await waitForHttp(`${nodeBaseUrl}/health`, nodeServer, "local node server");
  }

  const adminEnv = MODE === "live-local"
    ? {
        ...process.env,
        NODE_ENV: "development",
        ADMIN_JWT_SECRET: "admin-browser-smoke-development-secret",
        KWILS_API_BASE_URL: nodeBaseUrl,
        KWILS_NODE_API_BASE: nodeBaseUrl,
        [INTERNAL_TOKEN_ENV]: FAKE_INTERNAL_TOKEN,
        PUBLIC_RTMP_HOST: "",
      }
    : {
        ...process.env,
        NODE_ENV: "development",
        ADMIN_JWT_SECRET: "admin-browser-smoke-development-secret",
        KWILS_API_BASE_URL: "",
        KWILS_NODE_API_BASE: "",
        [INTERNAL_TOKEN_ENV]: "",
      };

  const adminRing = makeRing();
  let server;
  if (MODE !== "production-env") {
    server = spawn(nextBin, ["dev", "--webpack", "-p", String(port)], {
      cwd: adminRoot, env: adminEnv, stdio: ["ignore", "pipe", "pipe"],
    });
    for (const stream of [server.stdout, server.stderr]) stream.on("data", adminRing.sink);
  }

  let browser;
  const pageResults = [];
  let currentCheck = null;
  try {
    await waitForHttp(`${baseUrl}/admin/login`, server, MODE === "production-env" ? "production admin" : "admin dev server");
    browser = await chromium.launch({ headless: true });
    const context = await browser.newContext();
    const page = await context.newPage();
    const checks = MODE === "production-env" ? PRODUCTION_PAGE_CHECKS : PAGE_CHECKS;

    // 登录页 + 真实登录(本地 dev 夹具账号,非真实密码/secret)。
    let res = await page.goto(`${baseUrl}/admin/login`, { waitUntil: "domcontentloaded" });
    assert.ok(res && res.status() < 400, `/admin/login status ${res?.status()}`);
    let text = await pageText(page);
    let html = await page.content();
    await assertHealthyPage(page, checks[0], text, html);
    for (const token of checks[0].required) assert.ok(text.includes(token), `/admin/login missing ${token}`);
    pageResults.push({ path: checks[0].path, status: "PASS", required: checks[0].required, forbidden: checks[0].forbidden, error: "" });

    await page.locator('input[type="email"]').fill(MODE === "production-env" ? productionEmail : "admin@kwils.com");
    await page.locator('input[type="password"]').fill(MODE === "production-env" ? productionPassword : "KwilsAdmin123");
    await page.getByRole("button", { name: "登 录" }).click();
    await page.waitForURL("**/admin/dashboard", { timeout: 15_000 });

    for (const check of checks.slice(1)) {
      currentCheck = check;
      res = await page.goto(`${baseUrl}${check.path}`, { waitUntil: "domcontentloaded" });
      assert.ok(res && res.status() < 400, `${check.path} status ${res?.status()}`);
      text = await pageText(page);
      html = await page.content();
      await assertHealthyPage(page, check, text, html);
      for (const token of check.required) {
        assert.ok(text.includes(token), `${check.path} missing required text: ${token}`);
      }
      if (check.honest.length > 0) {
        assert.ok(
          check.honest.some((token) => text.includes(token)),
          `${check.path} missing honest/degraded state`
        );
      }
      pageResults.push({ path: check.path, status: "PASS", required: check.required, forbidden: check.forbidden, error: "" });
    }

    writeEvidence({ status: "PASS", pages: pageResults });
    console.log(`admin browser smoke OK (mode=${MODE})`);
  } catch (error) {
    const message = error instanceof Error ? error.stack || error.message : String(error);
    if (currentCheck && !pageResults.some((p) => p.path === currentCheck.path)) {
      pageResults.push({
        path: currentCheck.path,
        status: "FAIL",
        required: currentCheck.required,
        forbidden: currentCheck.forbidden,
        error: message,
      });
    }
    writeEvidence({ status: "FAIL", reason: message, pages: pageResults });
    console.error(`admin browser smoke FAILED (mode=${MODE})`);
    console.error(redact(message));
    if (MODE !== "production-env") {
      console.error("last admin dev server logs:");
      console.error(redact(adminRing.logs.join("").slice(-3000)));
    }
    if (MODE === "live-local") {
      console.error("last local node server logs:");
      console.error(redact(nodeRing.logs.join("").slice(-2000)));
    }
    process.exitCode = 1;
  } finally {
    if (browser) await browser.close();
    if (server) server.kill("SIGTERM");
    if (nodeServer) nodeServer.kill("SIGTERM");
    if (nodeDataDir) { try { fs.rmSync(nodeDataDir, { recursive: true, force: true }); } catch { /* best effort */ } }
  }
}

main();
