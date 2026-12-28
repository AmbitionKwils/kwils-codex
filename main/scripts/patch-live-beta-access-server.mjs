import { readFileSync, writeFileSync } from "node:fs";

const target = process.argv[2];
if (!target) {
  console.error("Usage: node scripts/patch-live-beta-access-server.mjs /path/to/server.js");
  process.exit(1);
}

const ownerMarker = "// ---- KWILS BETA ACCESS GATE: OWNER APPROVAL REQUIRED ----";
let source = readFileSync(target, "utf8");

if (source.includes(ownerMarker)) {
  console.log("[Kwils beta access patch] Existing protected gate marker found; no patch needed.");
  process.exit(0);
}

function replaceOrFail(search, replacement, label) {
  if (!source.includes(search)) {
    console.error(`[Kwils beta access patch] Cannot locate ${label}; aborting without writing.`);
    process.exit(1);
  }
  source = source.replace(search, replacement);
}

replaceOrFail(
  'const COOKIE_MAX_AGE = 30 * 24 * 60 * 60 * 1000;\n',
  `const COOKIE_MAX_AGE = 30 * 24 * 60 * 60 * 1000;

${ownerMarker}
// Do not remove or weaken this gate without explicit owner authorization.
const BETA_COOKIE_NAME = "kwils_beta_access";
const BETA_COOKIE_MAX_AGE = 12 * 60 * 60 * 1000;
const BETA_ACCESS_ACCOUNT = process.env.KWILS_BETA_ACCESS_ACCOUNT || "";
const BETA_ACCESS_PASSWORD_HASH = process.env.KWILS_BETA_ACCESS_PASSWORD_HASH || "";
const BETA_ACCESS_SECRET = process.env.KWILS_BETA_ACCESS_SECRET || "";

function readCookie(req, name) {
  const cookies = String(req.headers.cookie || "").split(";");
  const prefix = \`\${name}=\`;
  const value = cookies.map((cookie) => cookie.trim()).find((cookie) => cookie.startsWith(prefix));
  if (!value) return null;
  try { return decodeURIComponent(value.slice(prefix.length)); } catch { return null; }
}

function safeEqualText(left, right) {
  const a = Buffer.from(String(left));
  const b = Buffer.from(String(right));
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

function verifyBetaPassword(password) {
  const [saltHex, expectedHex] = BETA_ACCESS_PASSWORD_HASH.split(":");
  if (!saltHex || !expectedHex || !/^[a-f0-9]+$/i.test(saltHex) || !/^[a-f0-9]+$/i.test(expectedHex)) return false;
  const expected = Buffer.from(expectedHex, "hex");
  const actual = crypto.scryptSync(String(password || ""), Buffer.from(saltHex, "hex"), expected.length);
  return actual.length === expected.length && crypto.timingSafeEqual(actual, expected);
}

function signBetaAccessToken(account) {
  const payload = Buffer.from(JSON.stringify({ v: 1, account, expiresAt: Date.now() + BETA_COOKIE_MAX_AGE })).toString("base64url");
  const signature = crypto.createHmac("sha256", BETA_ACCESS_SECRET).update(payload).digest("hex");
  return \`\${payload}.\${signature}\`;
}

function hasBetaAccess(req) {
  if (!BETA_ACCESS_ACCOUNT || !BETA_ACCESS_PASSWORD_HASH || !BETA_ACCESS_SECRET) return false;
  const token = readCookie(req, BETA_COOKIE_NAME);
  if (!token) return false;
  const [payload, signature] = token.split(".");
  if (!payload || !signature) return false;
  const expected = crypto.createHmac("sha256", BETA_ACCESS_SECRET).update(payload).digest("hex");
  if (!safeEqualText(signature, expected)) return false;
  try {
    const data = JSON.parse(Buffer.from(payload, "base64url").toString("utf8"));
    return data.v === 1 && data.account === BETA_ACCESS_ACCOUNT && Number(data.expiresAt) > Date.now();
  } catch {
    return false;
  }
}

function requireBetaAccessPage(req, res, next) {
  if (hasBetaAccess(req)) return next();
  return res.redirect(302, "/");
}
// ---- END KWILS BETA ACCESS GATE ----
`,
  "cookie configuration"
);

replaceOrFail(
  'const app = express();\nconst PORT = process.env.PORT || 3000;\n\napp.use(express.json());',
  `const app = express();
const PORT = process.env.PORT || 3000;

app.set("trust proxy", 1);
app.use(express.json());`,
  "Express initialization"
);

replaceOrFail(
  `  next();
});

if (existsSync(DIST_DIR)) app.use(express.static(DIST_DIR, { index: false }));`,
  `  next();
});

app.get("/api/beta-access/status", (req, res) => {
  res.setHeader("Cache-Control", "no-store");
  res.json({ success: true, authenticated: hasBetaAccess(req) });
});

app.post("/api/beta-access/login", (req, res) => {
  const ip = req.ip || "unknown";
  if (!checkRateLimit(\`beta-access:\${ip}\`)) return res.status(429).json({ success: false, errors: ["尝试次数过多，请稍后再试。"] });
  const account = String(req.body.account || "").trim();
  const password = String(req.body.password || "");
  if (!safeEqualText(account, BETA_ACCESS_ACCOUNT) || !verifyBetaPassword(password)) {
    return res.status(401).json({ success: false, errors: ["账号或密码错误。"] });
  }
  res.cookie(BETA_COOKIE_NAME, signBetaAccessToken(account), {
    httpOnly: true,
    secure: true,
    sameSite: "strict",
    maxAge: BETA_COOKIE_MAX_AGE,
    path: "/"
  });
  res.json({ success: true });
});

app.post("/api/beta-access/logout", (_req, res) => {
  res.clearCookie(BETA_COOKIE_NAME, { httpOnly: true, secure: true, sameSite: "strict", path: "/" });
  res.json({ success: true });
});

app.use((req, res, next) => {
  if (req.path.startsWith("/api/") && !hasBetaAccess(req)) {
    return res.status(401).json({ success: false, errors: ["内测门禁未授权。"] });
  }
  next();
});

app.use((req, res, next) => {
  if ((req.path === "/preview" || req.path.startsWith("/preview/")) && !hasBetaAccess(req)) {
    return res.redirect(302, "/");
  }
  next();
});

if (existsSync(DIST_DIR)) app.use(express.static(DIST_DIR, { index: false }));`,
  "middleware insertion point"
);

replaceOrFail(
  `const DIST_INDEX = join(DIST_DIR, "index.html");
const CLIENT_INDEX = existsSync(DIST_INDEX) ? DIST_INDEX : join(__dirname, "index.html");`,
  `const DIST_INDEX = join(DIST_DIR, "index.html");
const PREVIEW_INDEX = join(DIST_DIR, "preview", "index.html");
const CLIENT_INDEX = existsSync(PREVIEW_INDEX) ? PREVIEW_INDEX : existsSync(DIST_INDEX) ? DIST_INDEX : join(__dirname, "index.html");
const GATE_INDEX = existsSync(DIST_INDEX) ? DIST_INDEX : CLIENT_INDEX;`,
  "page template paths"
);

replaceOrFail(
  `const htmlTemplate = readFileSync(CLIENT_INDEX, "utf-8");
function getAuthCookie(req) { const c = req.headers.cookie || ""; const m = c.match(new RegExp(COOKIE_NAME + "=([^;]+)")); return m ? m[1] : null; }`,
  `const htmlTemplate = readFileSync(CLIENT_INDEX, "utf-8");
const gateHtmlTemplate = readFileSync(GATE_INDEX, "utf-8");
function getAuthCookie(req) { const c = req.headers.cookie || ""; const m = c.match(new RegExp(COOKIE_NAME + "=([^;]+)")); return m ? m[1] : null; }`,
  "page templates"
);

replaceOrFail(
  `function servePage(req, res) {
  void req;
  res.setHeader("Content-Type", "text/html; charset=utf-8").send(htmlTemplate);
}

function serveSharePage(_req, res) {`,
  `function servePage(req, res) {
  void req;
  res.setHeader("Content-Type", "text/html; charset=utf-8").send(htmlTemplate);
}

function serveGatePage(req, res) {
  if (hasBetaAccess(req)) return res.redirect(302, "/preview");
  res.setHeader("Content-Type", "text/html; charset=utf-8").send(gateHtmlTemplate);
}

function serveSharePage(_req, res) {`,
  "gate page handler"
);

replaceOrFail(
  `// ---- serve pages ----
app.get("/s/:code", serveSharePage);
app.get("/", servePage);
app.get("*", (req, res) => {
  if (req.path.startsWith("/api/")) return res.status(404).json({ success: false, errors: ["Not found"] });
  servePage(req, res);
});`,
  `// ---- serve pages ----
app.get("/s/:code", requireBetaAccessPage, serveSharePage);
app.get("/", serveGatePage);
app.get(["/preview", "/preview/"], requireBetaAccessPage, servePage);
app.get("*", (req, res) => {
  if (req.path.startsWith("/api/")) return res.status(404).json({ success: false, errors: ["Not found"] });
  if (!hasBetaAccess(req)) return res.redirect(302, "/");
  servePage(req, res);
});`,
  "page routes"
);

writeFileSync(target, source);
console.log(`[Kwils beta access patch] Protected server gate installed in ${target}.`);
