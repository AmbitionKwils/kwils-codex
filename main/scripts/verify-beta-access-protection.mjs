import { existsSync, readFileSync } from "node:fs";

const allowChange = process.env.KWILS_ALLOW_BETA_ACCESS_CHANGE === "1";

const protectedRequirements = [
  {
    path: "app/page.tsx",
    snippets: ["<IntroAnimation />", "<BetaAccessGate />"]
  },
  {
    path: "app/preview/page.tsx",
    snippets: ["export default function PreviewPage()", "<Navbar />", "<Footer />"]
  },
  {
    path: "components/BetaAccessGate.tsx",
    snippets: [
      "/api/beta-access/status",
      "/api/beta-access/login",
      "内测阶段，",
      "暂时无法进入。",
      "当前页面不提供公开注册入口。"
    ]
  },
  {
    path: "scripts/patch-live-beta-access-server.mjs",
    snippets: [
      "KWILS BETA ACCESS GATE: OWNER APPROVAL REQUIRED",
      "/api/beta-access/login",
      "KWILS_BETA_ACCESS_PASSWORD_HASH",
      'sameSite: "strict"',
      'secure: true',
      "requireBetaAccessPage"
    ]
  }
];

function fail(message) {
  console.error(`\n[Kwils beta access protection] ${message}`);
  console.error("The private beta gate is owner-protected and must remain enabled.");
  console.error("Only proceed when the owner explicitly authorizes changing or removing the beta access gate.");
  console.error("For an approved gate task, set KWILS_ALLOW_BETA_ACCESS_CHANGE=1 during the intentional edit.\n");
  process.exit(1);
}

if (allowChange) {
  console.log("[Kwils beta access protection] Owner-authorized gate change mode enabled.");
}

for (const requirement of protectedRequirements) {
  if (!existsSync(requirement.path)) {
    if (!allowChange) fail(`Missing protected gate file: ${requirement.path}`);
    continue;
  }

  const contents = readFileSync(requirement.path, "utf8");
  for (const snippet of requirement.snippets) {
    if (!contents.includes(snippet) && !allowChange) {
      fail(`Protected gate requirement missing in ${requirement.path}: ${snippet}`);
    }
  }
}

console.log("[Kwils beta access protection] OK: private beta gate requirements passed.");
