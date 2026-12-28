import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const checks = [
  {
    path: "/var/www/kwils/server.js",
    snippets: [
      "KWILS BETA ACCESS GATE: OWNER APPROVAL REQUIRED",
      "/api/beta-access/status",
      "/api/beta-access/login",
      "KWILS_BETA_ACCESS_PASSWORD_HASH",
      'sameSite: "strict"',
      'secure: true',
      "requireBetaAccessPage"
    ]
  },
  {
    path: "/var/www/kwils/dist/index.html",
    snippets: ["内测阶段，", "暂时无法进入。"]
  },
  {
    path: "/var/www/kwils/dist/preview/index.html",
    snippets: ["Kwils", "AI Badminton Recording Platform"]
  },
  {
    path: "/etc/kwils/beta-access.env",
    snippets: ["KWILS_BETA_ACCESS_ACCOUNT=", "KWILS_BETA_ACCESS_PASSWORD_HASH=", "KWILS_BETA_ACCESS_SECRET="]
  }
];

function fail(message) {
  console.error(`[Kwils live beta access verification] ${message}`);
  process.exit(1);
}

function treeContains(root, snippet) {
  return readdirSync(root, { withFileTypes: true }).some((entry) => {
    const path = join(root, entry.name);
    if (entry.isDirectory()) return treeContains(path, snippet);
    return entry.isFile() && readFileSync(path, "utf8").includes(snippet);
  });
}

for (const check of checks) {
  if (!existsSync(check.path)) fail(`Missing required gate file: ${check.path}`);
  const contents = readFileSync(check.path, "utf8");
  for (const snippet of check.snippets) {
    if (!contents.includes(snippet)) fail(`Missing protected requirement in ${check.path}: ${snippet}`);
  }
}

const envMode = statSync("/etc/kwils/beta-access.env").mode & 0o777;
if (envMode !== 0o600) fail(`/etc/kwils/beta-access.env permissions must be 600, found ${envMode.toString(8)}`);

if (!treeContains("/var/www/kwils/dist/_next/static/chunks", "/api/beta-access/login")) {
  fail("Missing beta login endpoint in the compiled frontend chunks.");
}

console.log("[Kwils live beta access verification] OK: protected server gate is enabled.");
