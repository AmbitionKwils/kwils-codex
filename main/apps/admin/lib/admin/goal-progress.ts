export const GOAL_PROGRESS_DOC = "docs/KWILS_GOAL_PROGRESS.md";

export const GOAL_PROGRESS_MILESTONES = [
  {
    label: "Internal Beta",
    value: 75,
    note: "本地工程闭环基本可用;仍需真机与生产证据。",
    tone: "bg-emerald-500",
  },
  {
    label: "External Beta",
    value: 55,
    note: "核心媒体/后台链路可信;生产环境与直播/存储仍待验证。",
    tone: "bg-sky-500",
  },
  {
    label: "Commercial Release",
    value: 35,
    note: "还需支付会员、真实 AI 服务、监控合规与商业化闭环。",
    tone: "bg-amber-500",
  },
] as const;

export const GOAL_PROGRESS_PILLARS = [
  { label: "iOS App", value: 68, blocker: "真机采集/弱网上传待验" },
  { label: "Admin", value: 78, blocker: "生产 URL + QA 账号待验" },
  { label: "AI/Media", value: 52, blocker: "真实模型/训练服务待接" },
  { label: "Release/DevOps", value: 58, blocker: "SSE/存储/基线提交待验" },
  { label: "Business", value: 28, blocker: "支付/权益/增长待实装" },
  { label: "Training", value: 30, blocker: "训练 runner 与模型注册待实装" },
] as const;

export const GOAL_PROGRESS_RELEASE_GATE =
  "当前发布门禁仍是 NOT READY:需要 7 项真机 Field QA accepted、生产 browser smoke、SSE/存储/直播链路验证和源码基线拍板。";

export const GOAL_PROGRESS_NEXT_ACTIONS = [
  {
    label: "运行真机 Field QA,补齐 7 项证据并审批 accepted",
    owner: "Release / iOS",
    evidence: "device-field-qa 归档 + reviewer accepted",
    href: "/admin/media/dashboard",
    hrefLabel: "归档 Field QA 证据",
    command: "npm run ios:field-qa -- --open-summary",
  },
  {
    label: "用生产/预生产后台 URL 和 QA 账号跑 browser smoke",
    owner: "Release / Admin",
    evidence: "production-env browser smoke 通过日志",
    href: "/admin/media/config",
    hrefLabel: "检查运行环境",
    command: "ADMIN_BROWSER_SMOKE_BASE_URL=https://... ADMIN_BROWSER_SMOKE_EMAIL=... ADMIN_BROWSER_SMOKE_PASSWORD=... npm run browser-smoke:production-env",
  },
  {
    label: "验证生产 SSE、对象存储、直播中继和弱网上传恢复",
    owner: "Backend / iOS",
    evidence: "SSE/OSS/RTMP/DVR/storage/admin/app 全链路证据",
    href: "/admin/media/config",
    hrefLabel: "查看 runtime readiness",
    command: "no single safe local command; requires deployed env + logged-in device QA",
  },
  {
    label: "确认源码基线:首个私有仓库提交范围与忽略清单",
    owner: "Release Owner",
    evidence: "FIRST_BASELINE_COMMIT_MANIFEST + private repo decision",
    href: "/admin/release-check",
    hrefLabel: "查看源码基线状态",
    command: "manual approval required before commit/push",
  },
  {
    label: "接入真实训练 runner、模型注册和部署回传路径",
    owner: "AI / Backend",
    evidence: "training job runner + model artifact registry + app/server deployment path",
    href: "/admin/training",
    hrefLabel: "查看训练任务",
    command: "blocked until training runner endpoint and artifact registry are configured",
  },
] as const;
