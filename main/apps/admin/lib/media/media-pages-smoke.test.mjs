import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

// 媒体页 smoke(无需浏览器,可重复跑):
// 1) 六个媒体页存在且无旧助手/旧 3D 指挥中心残留;
// 2) recordings 不再硬编码 1080p(用真实分辨率字段);
// 3) ai-jobs / failed-jobs 含 retry/cancel 操作区(JobActions)与实时横幅(MediaLiveBanner)。

const here = path.dirname(fileURLToPath(import.meta.url));
const adminRoot = path.resolve(here, "..", "..");
const mediaPages = path.join(adminRoot, "app", "admin", "(panel)", "media");
const libMedia = path.join(adminRoot, "lib", "media");

const FORBIDDEN = [
  "Ma" + "vis", "ma" + "vis", "Ask" + "Ma" + "vis", "Ask " + "Ma" + "vis", "Ma" + "visProvider", "use" + "Ma" + "vis",
  "Ma" + "visHomeStage", ["KIN", "ETIC"].join(""), ["Ki", "netic", " Cat"].join(""), ["COMMAND", " CENTER"].join(""), ["Command", " Center"].join(""),
  "指挥" + "中心", "3D 多" + "智能体",
];

function read(p) {
  return fs.readFileSync(p, "utf8");
}

function walk(dir) {
  const out = [];
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name);
    const stat = fs.statSync(full);
    if (stat.isDirectory()) out.push(...walk(full));
    else if (/\.(tsx|ts|mjs)$/.test(name)) out.push(full);
  }
  return out;
}

test("六个媒体页文件都存在", () => {
  for (const rel of ["page.tsx", "recordings/page.tsx", "ai-jobs/page.tsx", "failed-jobs/page.tsx", "exports/page.tsx", "audit/page.tsx"]) {
    assert.ok(fs.existsSync(path.join(mediaPages, rel)), `缺少 ${rel}`);
  }
});

test("媒体页 + lib/media 全树无旧助手 / 旧 3D 指挥中心残留", () => {
  // 测试文件本身会把这些 token 写进断言里,扫描时排除 *.test.mjs。
  const files = [...walk(mediaPages), ...walk(libMedia)].filter((f) => !f.endsWith(".test.mjs"));
  for (const file of files) {
    const text = read(file);
    for (const token of FORBIDDEN) {
      assert.ok(!text.includes(token), `${path.relative(adminRoot, file)} 含残留: ${token}`);
    }
  }
});

test("recordings 页不再硬编码 1080p(分辨率来自真实数据)", () => {
  const text = read(path.join(mediaPages, "recordings", "page.tsx"));
  assert.ok(!text.includes("1080p"), "recordings/page.tsx 不应出现硬编码 1080p");
  // remote-map 也用动态分辨率(?? '未知'),不写死 1080p。
  const map = read(path.join(libMedia, "remote-map.mjs"));
  assert.ok(!map.includes('"1080p"') && !map.includes("'1080p'"), "remote-map.mjs 不应硬编码 1080p");
});

test("ai-jobs / failed-jobs 含 retry/cancel 操作区与实时横幅", () => {
  for (const rel of ["ai-jobs/page.tsx", "failed-jobs/page.tsx"]) {
    const text = read(path.join(mediaPages, rel));
    assert.ok(text.includes("JobActions"), `${rel} 应含 JobActions(retry/cancel 操作区)`);
    assert.ok(text.includes("MediaLiveBanner"), `${rel} 应含 MediaLiveBanner(实时提示)`);
  }
});

test("失败任务页通过 getAIJobs 真实/回退路径取数(不假装实时)", () => {
  const text = read(path.join(mediaPages, "failed-jobs", "page.tsx"));
  assert.ok(text.includes("getAIJobs"), "failed-jobs 应走 getAIJobs(真实优先,失败回退 mock)");
  assert.ok(text.includes("LiveBadge"), "failed-jobs 应显示实时/演示数据角标");
});

test("所有数据页都有 live/demo 标识", () => {
  for (const rel of ["dashboard/page.tsx", "recordings/page.tsx", "ai-jobs/page.tsx", "failed-jobs/page.tsx", "exports/page.tsx", "audit/page.tsx"]) {
    assert.ok(read(path.join(mediaPages, rel)).includes("LiveBadge"), `${rel} 应显示 LiveBadge(真实/演示标识)`);
  }
});

test("列表页空态不空白(DataTable 提供 empty 文案)", () => {
  for (const rel of ["recordings/page.tsx", "ai-jobs/page.tsx", "failed-jobs/page.tsx", "exports/page.tsx", "audit/page.tsx"]) {
    const text = read(path.join(mediaPages, rel));
    if (text.includes("DataTable")) {
      assert.ok(/empty\s*[=:]/.test(text) || text.includes("empty="), `${rel} 的 DataTable 应有 empty 空态文案,避免空白页`);
    }
  }
});

test("recordings 暴露真实采集元数据(分辨率 / 会话状态,非固定 1080p)", () => {
  const text = read(path.join(mediaPages, "recordings", "page.tsx"));
  assert.ok(text.includes("r.resolution"), "recordings 应渲染真实分辨率字段(r.resolution)");
  assert.ok(text.includes("会话状态") || text.includes("r.state"), "recordings 应展示会话状态");
  assert.ok(text.includes("r.frameRate") || text.includes("r.captureMode") || text.includes("r.cameraSlotIds"), "recordings 应展示采集元数据(帧率/模式/机位)");
});

test("仪表盘挂载可操作的发布证据面板(非只读模板)", () => {
  const dash = read(path.join(mediaPages, "dashboard", "page.tsx"));
  assert.ok(dash.includes("MediaReleaseEvidencePanel"), "dashboard 应渲染 MediaReleaseEvidencePanel");
  assert.ok(dash.includes("buildPreflightReport"), "dashboard 应在服务端算好 preflight 传给证据面板");

  const panelPath = path.join(mediaPages, "MediaReleaseEvidencePanel.tsx");
  assert.ok(fs.existsSync(panelPath), "应存在可操作的发布证据面板组件");
  const panel = read(panelPath);
  assert.ok(panel.includes('"use client"'), "发布证据面板是客户端组件(可交互填写)");
  assert.ok(panel.includes("localStorage"), "面板应把人工证据草稿存 localStorage");
  assert.ok(panel.includes("本机草稿"), "面板应明确说明 localStorage 只是本机草稿");
  assert.ok(panel.includes("buildReleaseEvidence"), "面板应复用纯逻辑 buildReleaseEvidence 重算就绪");
  assert.ok(panel.includes("clipboard"), "面板应支持复制证据文本");
  assert.ok(panel.includes("copyFailed"), "面板应在自动复制失败时提示手动复制");
});

test("发布证据面板绝不把内部 token 带进浏览器", () => {
  const panel = read(path.join(mediaPages, "MediaReleaseEvidencePanel.tsx"));
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "客户端绝不含内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "客户端绝不带 x-admin-token 头");
});

test("发布证据可归档到真实后端(经同源代理,非仅本机)", () => {
  const panel = read(path.join(mediaPages, "MediaReleaseEvidencePanel.tsx"));
  assert.ok(panel.includes("/api/admin/media/release-evidence"), "面板应通过同源代理归档证据");
  assert.ok(panel.includes("归档到后端"), "面板应提供归档到后端的操作");

  const routePath = path.join(adminRoot, "app", "api", "admin", "media", "release-evidence", "route.ts");
  assert.ok(fs.existsSync(routePath), "应存在发布证据归档代理路由");
  const route = read(routePath);
  assert.ok(route.includes("getSession"), "归档代理应校验管理员登录");
  assert.ok(!route.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "代理路由文件不内联 token 名");
  assert.ok(!route.includes("x-admin-token"), "代理路由不在浏览器侧带 token 头(由 remote 服务端注入)");
});

test("Production Smoke 证据可从 dashboard 导入归档(仍走审批门禁,客户端无 token)", () => {
  const dash = read(path.join(mediaPages, "dashboard", "page.tsx"));
  assert.ok(dash.includes("ProductionSmokeEvidenceImportPanel"), "dashboard 应渲染 ProductionSmokeEvidenceImportPanel");

  const panelPath = path.join(mediaPages, "ProductionSmokeEvidenceImportPanel.tsx");
  assert.ok(fs.existsSync(panelPath), "应存在 Production Smoke 证据导入组件");
  const panel = read(panelPath);
  assert.ok(panel.includes('"use client"'), "Production Smoke 导入应为客户端组件");
  assert.ok(panel.includes("Production Smoke 证据导入"), "组件应显示明确标题");
  assert.ok(panel.includes("production-browser-smoke"), "组件应说明归档 environment");
  assert.ok(panel.includes("buildProductionSmokeArchivePayload"), "组件应复用纯函数构造归档 payload");
  assert.ok(panel.includes("/api/admin/media/release-evidence"), "组件应通过既有同源代理归档");
  assert.ok(panel.includes("仍需") && panel.includes("accepted"), "组件应提醒仍需审批 accepted");
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "客户端不应出现内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "客户端不应带 x-admin-token 头");

  const pure = read(path.join(libMedia, "production-smoke-evidence-import.mjs"));
  assert.ok(pure.includes("PRODUCTION_SMOKE_ENVIRONMENT"), "应有 production smoke environment 常量");
  assert.ok(pure.includes("parseProductionSmokeEvidence"), "应有 summary 解析纯函数");
  assert.ok(pure.includes("buildProductionSmokeArchivePayload"), "应有归档 payload 纯函数");
});

test("发布证据面板可查看最近归档历史(列表 + 单条详情)", () => {
  const panel = read(path.join(mediaPages, "MediaReleaseEvidencePanel.tsx"));
  assert.ok(panel.includes("最近归档记录"), "面板应有最近归档记录区域");
  assert.ok(/fetch\(\s*["'`]\/api\/admin\/media\/release-evidence["'`]/.test(panel), "面板应 GET 列表代理");
  assert.ok(panel.includes("/api/admin/media/release-evidence/"), "面板应能按 id 拉取单条详情");
  assert.ok(panel.includes("后端未配置,暂无历史归档"), "未配置后端时应诚实显示无历史归档");
  assert.ok(panel.includes("evidence_text") && panel.includes("summary_json"), "详情应展示脱敏证据正文与摘要");

  const byId = path.join(adminRoot, "app", "api", "admin", "media", "release-evidence", "[id]", "route.ts");
  assert.ok(fs.existsSync(byId), "应存在单条归档读取代理路由");
  const route = read(byId);
  assert.ok(route.includes("getSession"), "单条归档代理应校验管理员登录");
  assert.ok(!route.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "单条代理文件不内联 token 名");
  assert.ok(!route.includes("x-admin-token"), "单条代理不在浏览器侧带 token 头");
});

test("发布证据可审批/签字(accepted/rejected/needs_changes)", () => {
  const panel = read(path.join(mediaPages, "MediaReleaseEvidencePanel.tsx"));
  assert.ok(panel.includes("审批 / 签字") || panel.includes("提交审批"), "面板应有审批控件");
  assert.ok(panel.includes("/review"), "面板应调用审批代理路由");
  assert.ok(panel.includes("needs_changes") && panel.includes("rejected") && panel.includes("accepted"), "应支持三种审批决定");
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "面板不含内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "面板不带 x-admin-token 头");

  const reviewRoute = path.join(adminRoot, "app", "api", "admin", "media", "release-evidence", "[id]", "review", "route.ts");
  assert.ok(fs.existsSync(reviewRoute), "应存在审批代理路由");
  const route = read(reviewRoute);
  assert.ok(route.includes("getSession"), "审批代理应校验管理员登录");
  assert.ok(route.includes("PATCH"), "审批代理应是 PATCH");
  assert.ok(!route.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "审批代理文件不内联 token 名");
  assert.ok(!route.includes("x-admin-token"), "审批代理不在浏览器侧带 token 头");
});

test("发布证据有审批历史时间线 + accepted evidence 门禁状态文案", () => {
  const panel = read(path.join(mediaPages, "MediaReleaseEvidencePanel.tsx"));
  assert.ok(panel.includes("审批历史"), "面板应展示审批历史时间线");
  assert.ok(panel.includes("/reviews"), "面板应拉取审批历史代理");
  assert.ok(panel.includes("accepted evidence required"), "面板应显示 accepted evidence 门禁状态文案");
  assert.ok(panel.includes("found") && panel.includes("missing"), "门禁状态应区分 found / missing");
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "面板不含内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "面板不带 x-admin-token 头");

  const reviewsRoute = path.join(adminRoot, "app", "api", "admin", "media", "release-evidence", "[id]", "reviews", "route.ts");
  assert.ok(fs.existsSync(reviewsRoute), "应存在审批历史代理路由");
  const route = read(reviewsRoute);
  assert.ok(route.includes("getSession"), "审批历史代理应校验管理员登录");
  assert.ok(!route.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "审批历史代理不内联 token 名");
  assert.ok(!route.includes("x-admin-token"), "审批历史代理不在浏览器侧带 token 头");
});

test("生产预检门禁含发布证据 accepted 前置项", () => {
  const preflight = read(path.join(libMedia, "media-preflight.mjs"));
  assert.ok(preflight.includes("release-evidence-accepted"), "preflight 应含 accepted evidence 门禁项");
  assert.ok(preflight.includes("acceptedEvidence"), "preflight 应接受 acceptedEvidence 入参");
});

test("系统发布检查页接入 accepted evidence 门禁(与媒体控制台一致)", () => {
  const sectionDir = path.join(adminRoot, "app", "admin", "(panel)", "[section]");

  // 1) 发布检查页只对 release-check 渲染门禁组件,服务端取真值。
  const sectionPage = read(path.join(sectionDir, "page.tsx"));
  assert.ok(sectionPage.includes("ReleaseCheckGate"), "section 页应渲染 ReleaseCheckGate");
  assert.ok(sectionPage.includes('"release-check"'), "门禁仅对 release-check 页渲染");

  // 2) 门禁组件复用 getReleaseEvidenceGate + releaseEvidenceGateItem,显示门禁文案,且无 token。
  const gate = read(path.join(sectionDir, "ReleaseCheckGate.tsx"));
  assert.ok(gate.includes("getReleaseEvidenceGate"), "应复用 getReleaseEvidenceGate(不重复散落逻辑)");
  assert.ok(gate.includes("releaseEvidenceGateItem"), "应复用纯函数 releaseEvidenceGateItem");
  assert.ok(gate.includes("发布证据已审批通过(accepted)") || gate.includes("release-evidence-accepted") || gate.includes("releaseEvidenceGateItem"), "应显示 accepted evidence 门禁项");
  assert.ok(gate.includes("missing"), "无 accepted 时应显示 missing/阻塞");
  assert.ok(gate.includes("found"), "有 accepted 时应显示 found/通过");
  assert.ok(!gate.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "门禁组件不含内部 token 名");
  assert.ok(!gate.includes("x-admin-token"), "门禁组件不带 x-admin-token 头");
});

test("发布检查页含 Runtime Readiness Evidence 溯源卡片(链接 config/dashboard,客户端无 token)", () => {
  const sectionDir = path.join(adminRoot, "app", "admin", "(panel)", "[section]");
  const gate = read(path.join(sectionDir, "ReleaseCheckGate.tsx"));
  assert.ok(gate.includes("运行环境证据(Runtime Readiness Evidence)"), "应展示运行环境证据溯源卡片");
  assert.ok(gate.includes("buildRuntimeReadinessProvenance"), "应复用 provenance 纯逻辑");
  assert.ok(gate.includes("listReleaseEvidence"), "应从发布证据归档列表读取溯源");
  assert.ok(gate.includes("/admin/media/config"), "应链接到生成/归档入口");
  assert.ok(gate.includes("/admin/media/dashboard"), "应链接到审批入口");
  assert.ok(gate.includes("后端未配置"), "未配置后端应诚实提示");
  assert.ok(gate.includes("不单独决定发布门禁") || gate.includes("仍由发布证据"), "须说明不单独决定门禁");
  assert.ok(!gate.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "ReleaseCheckGate 不含内部 token 名");
  assert.ok(!gate.includes("x-admin-token"), "ReleaseCheckGate 不带 x-admin-token 头");

  const prov = read(path.join(adminRoot, "lib", "admin", "runtime-readiness-provenance.mjs"));
  assert.ok(prov.includes("export function buildRuntimeReadinessProvenance"), "应导出 buildRuntimeReadinessProvenance");
  assert.ok(prov.includes("runtime-readiness"), "应按 environment=runtime-readiness 筛选");
  assert.ok(!prov.includes("KWILS_ADMIN_INTERNAL_TOKEN") && !prov.includes("x-admin-token"), "provenance 纯逻辑不含 token");
});

test("发布检查页整页结论被发布证据门禁压住(不仅是横幅)", () => {
  const sectionDir = path.join(adminRoot, "app", "admin", "(panel)", "[section]");
  const gate = read(path.join(sectionDir, "ReleaseCheckGate.tsx"));

  // 整页结论卡:折叠门禁 + RC 行,门禁 missing 时整页不可发布。
  assert.ok(gate.includes("buildReleaseCheckSummary"), "应复用 buildReleaseCheckSummary 计算整页结论");
  assert.ok(gate.includes("listRows"), "应服务端读取 RC 行参与整页判断");
  assert.ok(gate.includes("发布结论"), "应展示整页发布结论(RC Overall)");
  assert.ok(gate.includes("不可发布"), "门禁未通过时应显示不可发布");

  // 纯逻辑文件存在且导出整页结论函数。
  const summary = read(path.join(adminRoot, "lib", "admin", "release-check-summary.mjs"));
  assert.ok(summary.includes("export function buildReleaseCheckSummary"), "应导出 buildReleaseCheckSummary");
  assert.ok(summary.includes("发布证据未被 accepted"), "门禁未通过摘要应含 发布证据未被 accepted");
});

test("发布检查页显示总目标进度面板且不参与发布门禁计算", () => {
  const sectionDir = path.join(adminRoot, "app", "admin", "(panel)", "[section]");
  const sectionPage = read(path.join(sectionDir, "page.tsx"));
  const panel = read(path.join(sectionDir, "GoalProgressPanel.tsx"));
  const copy = read(path.join(sectionDir, "ActionCommandCopy.tsx"));
  const source = read(path.join(adminRoot, "lib", "admin", "goal-progress.ts"));

  assert.ok(sectionPage.includes("GoalProgressPanel"), "release-check 页应渲染 GoalProgressPanel");
  assert.ok(sectionPage.includes("只读展示,不参与发布门禁计算"), "页面应说明总目标进度只读且不参与门禁");
  assert.ok(panel.includes("GOAL_PROGRESS_MILESTONES"), "面板应复用统一进度数据源");
  assert.ok(panel.includes("总目标进度"), "面板应显示总目标进度标题");
  assert.ok(source.includes("Internal Beta") && source.includes("External Beta") && source.includes("Commercial Release"), "数据源应包含三阶段进度");
  assert.ok(source.includes("当前发布门禁仍是 NOT READY"), "数据源应诚实显示当前门禁状态");
  assert.ok(panel.includes("action.evidence") && panel.includes("action.command") && panel.includes("action.hrefLabel"), "面板应显示每个动作的证据/命令/入口");
  assert.ok(panel.includes("ActionCommandCopy"), "面板应支持复制占位命令");
  assert.ok(copy.includes("navigator.clipboard.writeText(command)") && copy.includes("复制命令"), "复制组件应只复制传入命令文本");
  assert.ok(!copy.includes("process.env") && !copy.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "复制组件不应读取 env 或内部 token");
  assert.ok(!panel.includes("getReleaseEvidenceGate"), "GoalProgressPanel 不应重新计算发布门禁");
  assert.ok(!panel.includes('href="/docs/KWILS_GOAL_PROGRESS.md"'), "面板不应暴露无效 docs 路由链接");
});

test("总目标进度文档与后台数据源保持一致", () => {
  const source = read(path.join(adminRoot, "lib", "admin", "goal-progress.ts"));
  const doc = read(path.join(adminRoot, "..", "..", "docs", "KWILS_GOAL_PROGRESS.md"));

  for (const [label, value] of [
    ["Internal Beta", "75"],
    ["External Beta", "55"],
    ["Commercial Release", "35"],
    ["iOS app core experience", "68"],
    ["Admin operations system", "78"],
    ["AI/media processing loop", "52"],
    ["Release/DevOps readiness", "58"],
    ["Commercialization/growth", "28"],
    ["Data/model training system", "30"],
  ]) {
    assert.ok(doc.includes(`| ${label} | ${value}% |`), `文档应记录 ${label}=${value}%`);
  }

  for (const token of ["Internal Beta", "External Beta", "Commercial Release", "value: 75", "value: 55", "value: 35"]) {
    assert.ok(source.includes(token), `数据源应含 ${token}`);
  }
  assert.ok(doc.includes("/admin/dashboard") && doc.includes("/admin/release-check"), "文档应说明后台可见入口");
  assert.ok(source.includes("GOAL_PROGRESS_NEXT_ACTIONS"), "数据源应导出下一步动作");
  assert.ok(source.includes("owner:") && source.includes("evidence:") && source.includes("command:"), "下一步动作应结构化 owner/evidence/command");
  assert.ok(doc.includes("| Priority | Action | Owner | Required evidence | Admin entry / command |"), "文档应以表格说明动作/负责人/证据/入口");
  assert.ok(doc.includes("npm run ios:field-qa -- --open-summary"), "文档应保留真机 Field QA 命令");
  assert.ok(doc.includes("ADMIN_BROWSER_SMOKE_BASE_URL=https://..."), "文档应用占位符说明生产 smoke 命令");
});

test("后台仪表盘第一屏提供总目标进度入口", () => {
  const dashboardDir = path.join(adminRoot, "app", "admin", "(panel)", "dashboard");
  const page = read(path.join(dashboardDir, "page.tsx"));
  const card = read(path.join(dashboardDir, "GoalProgressCard.tsx"));

  assert.ok(page.includes("GoalProgressCard"), "dashboard 应挂载总目标进度卡片");
  assert.ok(card.includes("GOAL_PROGRESS_MILESTONES"), "dashboard 进度卡应复用统一进度数据源");
  assert.ok(card.includes("GOAL_PROGRESS_NEXT_ACTIONS"), "dashboard 进度卡应展示下一步动作");
  assert.ok(card.includes("action.owner") && card.includes("action.hrefLabel"), "dashboard 进度卡应展示负责人和入口");
  assert.ok(card.includes("/admin/release-check"), "dashboard 进度卡应链接到完整发布检查页");
  assert.ok(card.includes("总目标进度"), "dashboard 进度卡应显示明确标题");
  assert.ok(!card.includes("getReleaseEvidenceGate"), "dashboard 进度卡不应重复计算发布门禁");
});

test("运行环境与发布预检入口在 media/config,复用 readiness reducer 且客户端不泄 token", () => {
  // 入口:media/config 顶部渲染 RuntimeReadinessPanel。
  const configPage = read(path.join(mediaPages, "config", "page.tsx"));
  assert.ok(configPage.includes("RuntimeReadinessPanel"), "media/config 应渲染运行环境预检面板");

  const panel = read(path.join(mediaPages, "RuntimeReadinessPanel.tsx"));
  assert.ok(panel.includes("buildRuntimeReadiness"), "面板应复用 buildRuntimeReadiness 纯判定");
  assert.ok(panel.includes("getRuntimeHealth"), "面板应通过 remote 服务端探活");
  assert.ok(panel.includes("getLiveRelayReadiness"), "面板应读取直播中继 readiness");
  assert.ok(panel.includes("Live Relay Readiness"), "面板应显示独立直播中继预检卡片");
  assert.ok(panel.includes("getReleaseEvidenceGate") && panel.includes("getReleaseCheckItems") && panel.includes("eventsConfigured"), "应复用现有发布证据/单项/SSE 判定,不重复造");
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "面板不含内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "面板不带 x-admin-token 头");

  // 纯逻辑:env 模板用占位符,不输出真实 token;缺 env 时 BLOCKED。
  const reducer = read(path.join(libMedia, "..", "admin", "runtime-readiness.mjs"));
  assert.ok(reducer.includes("export function buildRuntimeReadiness"), "应导出 buildRuntimeReadiness");
  assert.ok(reducer.includes("<same-internal-token-as-node>"), "env 模板必须用 token 占位符");
});

test("运行环境预检可一键生成脱敏证据包(复制/下载),客户端不泄 token", () => {
  // 面板挂载证据操作区,复用纯证据逻辑。
  const panel = read(path.join(mediaPages, "RuntimeReadinessPanel.tsx"));
  assert.ok(panel.includes("buildRuntimeReadinessEvidence"), "面板应复用证据纯逻辑");
  assert.ok(panel.includes("RuntimeEvidenceActions"), "面板应挂载证据操作区");

  // 客户端证据操作:复制 + 下载 .md/.json,不含 token。
  const actions = read(path.join(mediaPages, "RuntimeEvidenceActions.tsx"));
  assert.ok(actions.includes("复制证据文本"), "应支持复制证据文本");
  assert.ok(actions.includes("下载 .md") && actions.includes("下载 .json"), "应支持下载 .md/.json");
  assert.ok(actions.includes("不等于生产发布批准"), "应明确不等于生产发布批准");
  assert.ok(!actions.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "证据操作组件不含内部 token 名");
  assert.ok(!actions.includes("x-admin-token"), "证据操作组件不带 x-admin-token 头");

  // 证据纯逻辑模块存在且导出。
  const ev = read(path.join(libMedia, "..", "admin", "runtime-readiness-evidence.mjs"));
  assert.ok(ev.includes("export function buildRuntimeReadinessEvidence"), "应导出 buildRuntimeReadinessEvidence");
  assert.ok(ev.includes("redactEvidenceSecrets"), "应有脱敏函数");
});

test("运行环境预检证据可一键归档进发布证据归档/审批闭环(复用同源代理,无 token)", () => {
  const actions = read(path.join(mediaPages, "RuntimeEvidenceActions.tsx"));
  assert.ok(actions.includes("归档预检证据"), "应有归档预检证据按钮");
  assert.ok(actions.includes("/api/admin/media/release-evidence"), "应复用已有发布证据归档同源代理");
  assert.ok(actions.includes("未归档"), "失败时应明确未归档(非假成功)");
  assert.ok(actions.includes("仍需 reviewer 审批") || actions.includes("不等于发布批准"), "应提示归档不等于发布批准、仍需审批");
  assert.ok(!actions.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "归档操作组件不含内部 token 名");
  assert.ok(!actions.includes("x-admin-token"), "归档操作组件不带 x-admin-token 头");

  // 面板把归档 payload 传给客户端,映射纯逻辑在证据模块。
  const panel = read(path.join(mediaPages, "RuntimeReadinessPanel.tsx"));
  assert.ok(panel.includes("buildRuntimeReadinessArchivePayload"), "面板应复用归档 payload 映射纯逻辑");
  const evmod = read(path.join(libMedia, "..", "admin", "runtime-readiness-evidence.mjs"));
  assert.ok(evmod.includes("export function buildRuntimeReadinessArchivePayload"), "应导出 buildRuntimeReadinessArchivePayload");
});

test("release-check 单项走真实持久化面板 + 代理 + 审计历史(客户端无 token)", () => {
  const sectionDir = path.join(adminRoot, "app", "admin", "(panel)", "[section]");

  // 1) 发布检查页用 ReleaseCheckPanel 替换通用资源表;整页结论组件读真实后端行。
  const sectionPage = read(path.join(sectionDir, "page.tsx"));
  assert.ok(sectionPage.includes("ReleaseCheckPanel"), "release-check 页应渲染 ReleaseCheckPanel");
  const gate = read(path.join(sectionDir, "ReleaseCheckGate.tsx"));
  assert.ok(gate.includes("getReleaseCheckItems"), "整页结论应读真实后端 RC 行");

  // 2) 面板可编辑/保存单项 + 审计历史,通过同源代理,客户端不含 token。
  const panel = read(path.join(sectionDir, "ReleaseCheckPanel.tsx"));
  assert.ok(panel.includes("/api/admin/release-check/items"), "面板应通过同源代理读写单项");
  assert.ok(panel.includes("/history"), "面板应展示单项审计历史");
  assert.ok(panel.includes("保存单项") && panel.includes("updatedBy"), "面板应支持保存单项并带操作人");
  assert.ok(panel.includes("演示种子") || panel.includes("后端未配置"), "未配置后端应诚实降级");
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "面板不含内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "面板不带 x-admin-token 头");

  // 3) 三个代理路由存在、均 getSession、均不内联 token。
  const base = path.join(adminRoot, "app", "api", "admin", "release-check", "items");
  for (const rel of ["route.ts", path.join("[id]", "route.ts"), path.join("[id]", "history", "route.ts")]) {
    const p = path.join(base, rel);
    assert.ok(fs.existsSync(p), `应存在代理路由 ${rel}`);
    const r = read(p);
    assert.ok(r.includes("getSession"), `${rel} 应校验管理员登录`);
    assert.ok(!r.includes("KWILS_ADMIN_INTERNAL_TOKEN"), `${rel} 不内联 token 名`);
    assert.ok(!r.includes("x-admin-token"), `${rel} 不在浏览器侧带 token 头`);
  }
});

test("admin token 不进浏览器:实时横幅走同源代理,客户端不含内部 token", () => {
  const banner = read(path.join(mediaPages, "MediaLiveBanner.tsx"));
  assert.ok(banner.includes('"use client"'), "MediaLiveBanner 是客户端组件");
  assert.ok(banner.includes("/api/admin/media/events"), "应连同源代理 /api/admin/media/events");
  assert.ok(!banner.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "客户端绝不含内部 token 名");
  assert.ok(!banner.includes("x-admin-token"), "客户端绝不带 x-admin-token 头");
  // 代理路由存在且在服务端注入 token。
  const proxy = read(path.join(adminRoot, "app", "api", "admin", "media", "events", "route.ts"));
  assert.ok(proxy.includes("x-admin-token") && proxy.includes("getSession"), "代理路由应校验登录并在服务端注入 token");
});

test("Production Chain Evidence 面板暴露 runner 命令、证据文件清单和 BLOCKED 防误用提示", () => {
  const panel = read(path.join(mediaPages, "ProductionChainEvidencePanel.tsx"));

  assert.ok(panel.includes('npm run production-chain:qa -- --operator "<operator-name>"'), "应显示创建 evidence run 的占位符命令");
  assert.ok(panel.includes('npm run production-chain:qa -- --resume runs/production-chain/<timestamp> --operator "<operator-name>"'), "应显示 resume 占位符命令");
  assert.ok(panel.includes("navigator.clipboard.writeText(command)"), "复制按钮只能复制传入的占位符命令");
  assert.ok(panel.includes("PRODUCTION_CHAIN_REQUIRED_ITEMS.map") && panel.includes("item.file"), "8 个证据文件名应来自共享 definitions");
  assert.ok(panel.includes("SUMMARY.md"), "应指导 operator 粘贴生成的 SUMMARY.md");
  assert.ok(panel.includes("SUMMARY.json"), "应指导 operator 粘贴生成的 SUMMARY.json");
  assert.ok(panel.includes("MANUAL") && panel.includes("BLOCKED"), "应说明未完成 summary 只能按 BLOCKED 归档");
  assert.ok(!panel.includes("process.env"), "客户端面板不应读取 env");
  assert.ok(!panel.includes("KWILS_ADMIN_INTERNAL_TOKEN"), "客户端面板不应暴露内部 token 名");
  assert.ok(!panel.includes("x-admin-token"), "客户端面板不应带 x-admin-token 头");
});
