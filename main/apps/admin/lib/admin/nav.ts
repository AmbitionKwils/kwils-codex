// Kwils 后台 —— 角色与导航的唯一事实来源(single source of truth)。
// 「各角色可访问哪些页面」完全由本文件的 NAV.roles 推导,改这里即生效。

export type Role =
  | "super_admin"
  | "operator"
  | "ai_admin"
  | "venue_admin"
  | "reviewer";

export const ROLES: Role[] = [
  "super_admin",
  "operator",
  "ai_admin",
  "venue_admin",
  "reviewer",
];

export const ROLE_LABELS: Record<Role, string> = {
  super_admin: "超级管理员",
  operator: "运营",
  ai_admin: "AI 管理员",
  venue_admin: "场馆管理员",
  reviewer: "内容审核员",
};

export const ROLE_DESC: Record<Role, string> = {
  super_admin: "拥有全部后台权限",
  operator: "用户、内容、举报、约球",
  ai_admin: "数据集、标注、训练、模型、AI 任务",
  venue_admin: "场馆、设备、球场",
  reviewer: "内容审核、举报处理",
};

export interface NavItem {
  slug: string; // 路由:/admin/<slug>
  label: string;
  desc: string;
  group: string;
  icon: string; // lucide-react 图标名
  roles: Role[]; // 哪些非超管角色可访问(super_admin 永远可访问)
  href?: string; // 自定义固定路由(如设置页);留空则为 /admin/<slug>
}

export const NAV: NavItem[] = [
  // 概览(所有后台角色)
  { slug: "dashboard", label: "仪表盘", desc: "后台总览与快捷入口", group: "概览", icon: "LayoutDashboard", roles: ["operator", "ai_admin", "venue_admin", "reviewer"] },

  // 运营(operator)
  { slug: "users", label: "用户管理", desc: "账号、资料、封禁与申诉", group: "运营", icon: "Users", roles: ["operator"] },
  { slug: "content", label: "内容管理", desc: "高光、帖子、装备/教学内容", group: "运营", icon: "FileText", roles: ["operator"] },
  { slug: "reports", label: "举报管理", desc: "用户举报的受理与分派", group: "运营", icon: "Flag", roles: ["operator"] },
  { slug: "matches", label: "约球管理", desc: "约球局、报名、场次运营", group: "运营", icon: "CalendarClock", roles: ["operator"] },
  { slug: "membership", label: "会员与权益", desc: "会员状态、套餐、云空间权益", group: "运营", icon: "CreditCard", roles: ["operator"] },

  // 社区(Arena)
  { slug: "arena-posts", label: "Arena 帖子", desc: "社区帖子、赛事动态与互动状态", group: "社区", icon: "MessageSquare", roles: ["operator", "reviewer"] },

  // AI(ai_admin)
  { slug: "datasets", label: "数据集", desc: "训练数据集与版本", group: "AI", icon: "Database", roles: ["ai_admin"] },
  { slug: "annotation", label: "标注", desc: "标注任务与质检", group: "AI", icon: "PenTool", roles: ["ai_admin"] },
  { slug: "training", label: "训练任务", desc: "训练任务、超参与日志", group: "AI", icon: "Cpu", roles: ["ai_admin"] },
  { slug: "models", label: "模型", desc: "模型版本、指标与发布", group: "AI", icon: "Boxes", roles: ["ai_admin"] },
  { slug: "ai-tasks", label: "AI Jobs", desc: "球场识别 / 高光 / 回放任务队列", group: "AI", icon: "Sparkles", roles: ["ai_admin"] },

  // 媒体(operator + ai_admin):录像/资产/AI任务/导出/Provider/模型/审计 全链路
  { slug: "media", label: "媒体控制台", desc: "录像/资产/AI任务/导出/Provider/审计", group: "媒体", icon: "Cctv", roles: ["operator", "ai_admin"], href: "/admin/media/dashboard" },
  { slug: "recordings", label: "录像", desc: "Capture 保存、上传与回放状态", group: "媒体", icon: "Film", roles: ["operator", "ai_admin"] },
  { slug: "highlights", label: "高光", desc: "AI 高光候选、发布与导出状态", group: "媒体", icon: "Clapperboard", roles: ["operator", "ai_admin", "reviewer"] },
  { slug: "storage", label: "存储", desc: "云空间、对象存储、上传失败队列", group: "媒体", icon: "HardDrive", roles: ["operator", "ai_admin"] },

  // 场馆(venue_admin)
  { slug: "venues", label: "场馆", desc: "场馆资料与营业信息", group: "场馆", icon: "Building2", roles: ["venue_admin"] },
  { slug: "devices", label: "设备", desc: "多机位录像设备与状态", group: "场馆", icon: "Cctv", roles: ["venue_admin"] },
  { slug: "courts", label: "球场", desc: "球场编号、排期与校准", group: "场馆", icon: "LandPlot", roles: ["venue_admin"] },

  // 审核(reviewer)
  { slug: "content-review", label: "内容审核", desc: "待审内容队列与处置", group: "审核", icon: "ShieldCheck", roles: ["reviewer"] },
  { slug: "report-handling", label: "举报处理", desc: "举报核实与处罚执行", group: "审核", icon: "Gavel", roles: ["reviewer"] },

  // 系统(仅 super_admin)
  { slug: "ai-providers", label: "AI Provider", desc: "AI Operations 模型服务商配置(中性,独立于已移除的旧助手壳)", group: "系统", icon: "Server", roles: [], href: "/admin/settings/ai-providers" },
  { slug: "system-settings", label: "系统设置", desc: "环境、任务开关、Beta 发布配置", group: "系统", icon: "Settings", roles: [] },
  { slug: "release-check", label: "发布检查", desc: "RC 验收项、阻塞状态与责任人", group: "系统", icon: "ClipboardCheck", roles: ["operator", "ai_admin", "venue_admin", "reviewer"] },
];

export const NAV_GROUPS = ["概览", "运营", "社区", "AI", "媒体", "场馆", "审核", "系统"];

/** super_admin 可访问全部;其余角色按 NAV.roles 控制。 */
export function canAccess(role: Role, item: NavItem): boolean {
  return role === "super_admin" || item.roles.includes(role);
}

export function visibleNav(role: Role): NavItem[] {
  return NAV.filter((item) => canAccess(role, item));
}

export function findNav(slug: string): NavItem | undefined {
  return NAV.find((item) => item.slug === slug);
}
