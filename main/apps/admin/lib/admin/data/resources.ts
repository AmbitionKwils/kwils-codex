// 各后台模块的「列定义 + 筛选 + 种子数据」注册表。
// 开发阶段使用种子数据(贴近 Kwils 真实业务);后续把 store 的读写换成
// server/(Express)接口即可,前端表格引擎与角色守卫无需改动。

export type CellType =
  | "primary" // 加粗主文本
  | "text"
  | "muted"
  | "badge" // 状态徽标(颜色按取值自动判定)
  | "tags"
  | "progress" // 0-100
  | "metric"; // 指标数字,强调色

export interface ResourceColumn {
  key: string;
  label: string;
  type: CellType;
  width?: number; // 栅格份额(共 24)
}

export interface ResourceRow {
  id: string;
  [key: string]: unknown;
}

export interface ResourceConfig {
  /** 状态字段(用于行操作切换) */
  statusKey?: string;
  /** 行操作:label + 把 statusKey 置为 value */
  actions?: { label: string; value: string; tone?: "ok" | "warn" | "danger" }[];
  filters: { label: string; field?: string; value?: string }[];
  columns: ResourceColumn[];
  seed: ResourceRow[];
}

const ALL = { label: "全部" };

export const RESOURCES: Record<string, ResourceConfig> = {
  // ───────── 运营 ─────────
  users: {
    statusKey: "status",
    actions: [
      { label: "封禁", value: "已封禁", tone: "danger" },
      { label: "解封", value: "正常", tone: "ok" },
    ],
    filters: [ALL, { label: "正常", field: "status", value: "正常" }, { label: "待审核", field: "status", value: "待审核" }, { label: "已封禁", field: "status", value: "已封禁" }],
    columns: [
      { key: "name", label: "用户", type: "primary", width: 6 },
      { key: "contact", label: "手机 / 邮箱", type: "muted", width: 6 },
      { key: "level", label: "等级", type: "text", width: 3 },
      { key: "videos", label: "录像", type: "text", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
      { key: "joined", label: "注册时间", type: "muted", width: 3 },
    ],
    seed: [
      { id: "u1001", name: "鱼跃的老王", contact: "138****2231", level: "中级", videos: 42, status: "正常", joined: "2026-01-12" },
      { id: "u1002", name: "羽神阿凯", contact: "kai@example.com", level: "高级", videos: 88, status: "正常", joined: "2025-11-03" },
      { id: "u1003", name: "球友小满", contact: "150****8890", level: "新手", videos: 6, status: "待审核", joined: "2026-06-08" },
      { id: "u1004", name: "刷屏广告号", contact: "spam@spam.io", level: "新手", videos: 0, status: "已封禁", joined: "2026-05-30" },
      { id: "u1005", name: "教练 Lina", contact: "lina@kwils.com", level: "教练", videos: 213, status: "正常", joined: "2025-09-21" },
      { id: "u1006", name: "装备控大鹏", contact: "139****0042", level: "中级", videos: 31, status: "正常", joined: "2026-02-18" },
      { id: "u1007", name: "夜场常客", contact: "157****7781", level: "中级", videos: 19, status: "待审核", joined: "2026-06-09" },
    ],
  },

  content: {
    statusKey: "status",
    actions: [
      { label: "下架", value: "已隐藏", tone: "danger" },
      { label: "恢复", value: "已发布", tone: "ok" },
    ],
    filters: [ALL, { label: "高光", field: "type", value: "高光" }, { label: "帖子", field: "type", value: "帖子" }, { label: "装备", field: "type", value: "装备" }, { label: "教学", field: "type", value: "教学" }, { label: "已隐藏", field: "status", value: "已隐藏" }],
    columns: [
      { key: "title", label: "标题", type: "primary", width: 8 },
      { key: "type", label: "类型", type: "tags", width: 3 },
      { key: "author", label: "作者", type: "text", width: 4 },
      { key: "likes", label: "点赞", type: "text", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
      { key: "updated", label: "更新", type: "muted", width: 3 },
    ],
    seed: [
      { id: "c2001", title: "18 秒连续防守,最后一拍反杀", type: "高光", author: "教练 Lina", likes: 932, status: "已发布", updated: "2026-06-09" },
      { id: "c2002", title: "1000 元内进攻拍怎么选", type: "装备", author: "装备控大鹏", likes: 651, status: "已发布", updated: "2026-06-08" },
      { id: "c2003", title: "网前搓球不是靠手腕,是靠触球点", type: "教学", author: "教练 Lina", likes: 770, status: "已发布", updated: "2026-06-07" },
      { id: "c2004", title: "震惊!点击领取免费球拍(广告)", type: "帖子", author: "刷屏广告号", likes: 3, status: "已隐藏", updated: "2026-06-06" },
      { id: "c2005", title: "混双多拍 32 拍,防守质量拉满", type: "高光", author: "鱼跃的老王", likes: 1564, status: "已发布", updated: "2026-06-05" },
      { id: "c2006", title: "新手别盲买高磅数球线", type: "装备", author: "球友小满", likes: 388, status: "草稿", updated: "2026-06-10" },
    ],
  },

  reports: {
    statusKey: "status",
    actions: [
      { label: "受理", value: "处理中", tone: "warn" },
      { label: "驳回", value: "已驳回", tone: "danger" },
      { label: "完成", value: "已处理", tone: "ok" },
    ],
    filters: [ALL, { label: "待处理", field: "status", value: "待处理" }, { label: "处理中", field: "status", value: "处理中" }, { label: "已处理", field: "status", value: "已处理" }],
    columns: [
      { key: "target", label: "举报对象", type: "primary", width: 7 },
      { key: "reason", label: "类型", type: "tags", width: 4 },
      { key: "reporter", label: "举报人", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
      { key: "created", label: "时间", type: "muted", width: 3 },
    ],
    seed: [
      { id: "r3001", target: "帖子:震惊!点击领取免费球拍", reason: "垃圾广告", reporter: "羽神阿凯", status: "待处理", created: "2026-06-10 09:12" },
      { id: "r3002", target: "用户:刷屏广告号", reason: "骚扰", reporter: "球友小满", status: "处理中", created: "2026-06-10 08:40" },
      { id: "r3003", target: "评论:辱骂内容", reason: "辱骂", reporter: "教练 Lina", status: "待处理", created: "2026-06-09 21:33" },
      { id: "r3004", target: "高光:盗用他人视频", reason: "侵权", reporter: "鱼跃的老王", status: "待处理", created: "2026-06-09 18:05" },
      { id: "r3005", target: "帖子:线下交易诈骗", reason: "诈骗", reporter: "装备控大鹏", status: "已处理", created: "2026-06-08 14:20" },
    ],
  },

  matches: {
    statusKey: "status",
    actions: [
      { label: "关闭", value: "已关闭", tone: "danger" },
      { label: "重新开放", value: "报名中", tone: "ok" },
    ],
    filters: [ALL, { label: "报名中", field: "status", value: "报名中" }, { label: "已满", field: "status", value: "已满" }, { label: "已关闭", field: "status", value: "已关闭" }],
    columns: [
      { key: "title", label: "约球局", type: "primary", width: 7 },
      { key: "venue", label: "场馆", type: "text", width: 5 },
      { key: "time", label: "时间", type: "muted", width: 4 },
      { key: "people", label: "人数", type: "text", width: 2 },
      { key: "fee", label: "费用", type: "text", width: 2 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "m4001", title: "今晚 7:30 双打缺 1 人", venue: "青岛羽羽中心", time: "今晚 19:30", people: "3/4", fee: "AA", status: "报名中" },
      { id: "m4002", title: "周六下午混双局", venue: "朝阳全民健身中心", time: "周六 15:00", people: "2/4", fee: "AA", status: "报名中" },
      { id: "m4003", title: "周末男双对抗", venue: "成都高新体育馆", time: "周日 10:00", people: "4/4", fee: "免费", status: "已满" },
      { id: "m4004", title: "新手友好教学局", venue: "青岛羽羽中心", time: "周三 20:00", people: "5/8", fee: "AA", status: "报名中" },
      { id: "m4005", title: "夜场高水平局", venue: "深圳湾体育中心", time: "已结束", people: "8/8", fee: "AA", status: "已关闭" },
    ],
  },

  membership: {
    statusKey: "status",
    actions: [
      { label: "激活", value: "已激活", tone: "ok" },
      { label: "暂停", value: "已暂停", tone: "warn" },
      { label: "冻结", value: "已冻结", tone: "danger" },
    ],
    filters: [ALL, { label: "已激活", field: "status", value: "已激活" }, { label: "已暂停", field: "status", value: "已暂停" }, { label: "已冻结", field: "status", value: "已冻结" }],
    columns: [
      { key: "member", label: "会员", type: "primary", width: 6 },
      { key: "plan", label: "套餐", type: "tags", width: 3 },
      { key: "quota", label: "云空间", type: "text", width: 4 },
      { key: "renewal", label: "续费", type: "muted", width: 4 },
      { key: "source", label: "来源", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "mem1", member: "教练 Lina", plan: "Pro Beta", quota: "82/200GB", renewal: "2026-07-01", source: "开发测试账号", status: "已激活" },
      { id: "mem2", member: "鱼跃的老王", plan: "Starter", quota: "14/30GB", renewal: "2026-06-30", source: "Beta 邀请", status: "已激活" },
      { id: "mem3", member: "夜场常客", plan: "Trial", quota: "29/30GB", renewal: "待确认", source: "本地演示", status: "已暂停" },
      { id: "mem4", member: "刷屏广告号", plan: "Trial", quota: "0/5GB", renewal: "—", source: "风控", status: "已冻结" },
    ],
  },

  "arena-posts": {
    statusKey: "status",
    actions: [
      { label: "推荐", value: "已推荐", tone: "ok" },
      { label: "下架", value: "已下架", tone: "danger" },
      { label: "恢复", value: "已发布", tone: "ok" },
    ],
    filters: [ALL, { label: "已发布", field: "status", value: "已发布" }, { label: "待审核", field: "status", value: "待审核" }, { label: "已推荐", field: "status", value: "已推荐" }, { label: "已下架", field: "status", value: "已下架" }],
    columns: [
      { key: "title", label: "帖子", type: "primary", width: 8 },
      { key: "category", label: "板块", type: "tags", width: 3 },
      { key: "author", label: "作者", type: "text", width: 4 },
      { key: "engagement", label: "互动", type: "metric", width: 3 },
      { key: "risk", label: "风险", type: "badge", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "ap1", title: "周末青岛混双约球,缺 1 位女双搭档", category: "约球", author: "鱼跃的老王", engagement: 38, risk: "低", status: "已发布" },
      { id: "ap2", title: "连续防守 26 拍,这段 AI 高光能剪出来吗", category: "高光", author: "教练 Lina", engagement: 144, risk: "低", status: "已推荐" },
      { id: "ap3", title: "线下交易球拍请先转账", category: "装备", author: "陌生卖家", engagement: 4, risk: "高", status: "待审核" },
      { id: "ap4", title: "深圳湾夜场水平局复盘", category: "比赛", author: "羽神阿凯", engagement: 67, risk: "中", status: "已发布" },
    ],
  },

  // ───────── AI ─────────
  datasets: {
    statusKey: "status",
    actions: [{ label: "标记就绪", value: "就绪", tone: "ok" }, { label: "重建", value: "构建中", tone: "warn" }],
    filters: [ALL, { label: "检测", field: "task", value: "检测" }, { label: "姿态", field: "task", value: "姿态" }, { label: "轨迹", field: "task", value: "轨迹" }],
    columns: [
      { key: "name", label: "数据集", type: "primary", width: 7 },
      { key: "task", label: "任务", type: "tags", width: 3 },
      { key: "samples", label: "样本", type: "text", width: 3 },
      { key: "version", label: "版本", type: "muted", width: 3 },
      { key: "license", label: "许可", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "d5001", name: "badminton_challenge(球员检测)", task: "检测", samples: "151/27", version: "v1", license: "CC0", status: "就绪" },
      { id: "d5002", name: "court_keypoints", task: "检测", samples: "0", version: "—", license: "自采", status: "构建中" },
      { id: "d5003", name: "shuttle_trajectory", task: "轨迹", samples: "0", version: "—", license: "自采", status: "待数据" },
      { id: "d5004", name: "pose_action", task: "姿态", samples: "0", version: "—", license: "Apache-2.0", status: "待数据" },
    ],
  },

  annotation: {
    statusKey: "status",
    actions: [{ label: "通过质检", value: "已质检", tone: "ok" }, { label: "打回", value: "返工", tone: "danger" }],
    filters: [ALL, { label: "进行中", field: "status", value: "进行中" }, { label: "待质检", field: "status", value: "待质检" }, { label: "已质检", field: "status", value: "已质检" }],
    columns: [
      { key: "task", label: "标注任务", type: "primary", width: 7 },
      { key: "dataset", label: "数据集", type: "muted", width: 5 },
      { key: "annotator", label: "标注员", type: "text", width: 3 },
      { key: "progress", label: "进度", type: "progress", width: 5 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "a6001", task: "球场四角点标注", dataset: "court_keypoints", annotator: "标注组 A", progress: 64, status: "进行中" },
      { id: "a6002", task: "球员框 + ID", dataset: "badminton_challenge", annotator: "标注组 B", progress: 100, status: "待质检" },
      { id: "a6003", task: "羽球轨迹打点", dataset: "shuttle_trajectory", annotator: "标注组 A", progress: 18, status: "进行中" },
      { id: "a6004", task: "击球动作分类", dataset: "pose_action", annotator: "标注组 C", progress: 100, status: "已质检" },
    ],
  },

  training: {
    statusKey: "status",
    actions: [{ label: "停止", value: "已停止", tone: "danger" }],
    filters: [ALL, { label: "进行中", field: "status", value: "进行中" }, { label: "已完成", field: "status", value: "已完成" }, { label: "失败", field: "status", value: "失败" }],
    columns: [
      { key: "name", label: "训练任务", type: "primary", width: 6 },
      { key: "base", label: "基础模型", type: "muted", width: 4 },
      { key: "progress", label: "进度", type: "progress", width: 5 },
      { key: "metric", label: "mAP50", type: "metric", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
      { key: "started", label: "开始", type: "muted", width: 3 },
    ],
    seed: [
      { id: "t7001", name: "player_detection_baseline", base: "YOLOv8n", progress: 100, metric: "0.995", status: "已完成", started: "2026-06-10 18:00" },
      { id: "t7002", name: "court_detector_v0", base: "YOLOv8n", progress: 42, metric: "—", status: "进行中", started: "2026-06-10 20:10" },
      { id: "t7003", name: "shuttle_track_v0", base: "TrackNetV3", progress: 0, metric: "—", status: "排队", started: "—" },
      { id: "t7004", name: "pose_action_v0", base: "MMAction2", progress: 0, metric: "—", status: "失败", started: "2026-06-09 22:30" },
    ],
  },

  models: {
    statusKey: "status",
    actions: [{ label: "发布", value: "已发布", tone: "ok" }, { label: "下线", value: "已下线", tone: "danger" }],
    filters: [ALL, { label: "已发布", field: "status", value: "已发布" }, { label: "灰度", field: "status", value: "灰度" }, { label: "已下线", field: "status", value: "已下线" }],
    columns: [
      { key: "name", label: "模型", type: "primary", width: 6 },
      { key: "version", label: "版本", type: "muted", width: 2 },
      { key: "task", label: "任务", type: "tags", width: 3 },
      { key: "metric", label: "mAP50", type: "metric", width: 3 },
      { key: "size", label: "大小", type: "text", width: 3 },
      { key: "format", label: "格式", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "mo8001", name: "player_detection_baseline", version: "v1", task: "检测", metric: "0.995", size: "6.2MB", format: "PyTorch", status: "灰度" },
      { id: "mo8002", name: "court_detector", version: "—", task: "检测", metric: "—", size: "—", format: "CoreML(待导出)", status: "未发布" },
      { id: "mo8003", name: "shuttle_tracker", version: "—", task: "轨迹", metric: "—", size: "—", format: "ONNX(待导出)", status: "未发布" },
    ],
  },

  "ai-tasks": {
    statusKey: "status",
    actions: [{ label: "重试", value: "排队中", tone: "warn" }, { label: "取消", value: "已取消", tone: "danger" }],
    filters: [ALL, { label: "排队中", field: "status", value: "排队中" }, { label: "处理中", field: "status", value: "处理中" }, { label: "已完成", field: "status", value: "已完成" }, { label: "失败", field: "status", value: "失败" }],
    columns: [
      { key: "kind", label: "任务类型", type: "tags", width: 4 },
      { key: "source", label: "关联录像", type: "primary", width: 7 },
      { key: "progress", label: "进度", type: "progress", width: 5 },
      { key: "status", label: "状态", type: "badge", width: 3 },
      { key: "submitted", label: "提交", type: "muted", width: 4 },
    ],
    seed: [
      { id: "k9001", kind: "高光生成", source: "2026-06-10 青岛羽羽中心 3号场", progress: 100, status: "已完成", submitted: "10:20" },
      { id: "k9002", kind: "球场识别", source: "2026-06-10 朝阳健身中心", progress: 60, status: "处理中", submitted: "10:35" },
      { id: "k9003", kind: "回放切片", source: "2026-06-10 成都高新", progress: 0, status: "排队中", submitted: "10:41" },
      { id: "k9004", kind: "高光生成", source: "2026-06-09 深圳湾", progress: 0, status: "失败", submitted: "昨天 22:10" },
    ],
  },

  // ───────── 媒体 / Replay ─────────
  recordings: {
    statusKey: "status",
    actions: [
      { label: "标记已同步", value: "已同步", tone: "ok" },
      { label: "重试上传", value: "上传中", tone: "warn" },
      { label: "标记失败", value: "上传失败", tone: "danger" },
    ],
    filters: [ALL, { label: "本地已保存", field: "status", value: "本地已保存" }, { label: "上传中", field: "status", value: "上传中" }, { label: "已同步", field: "status", value: "已同步" }, { label: "上传失败", field: "status", value: "上传失败" }],
    columns: [
      { key: "title", label: "录像", type: "primary", width: 7 },
      { key: "court", label: "球场", type: "text", width: 5 },
      { key: "duration", label: "时长", type: "muted", width: 2 },
      { key: "markers", label: "打点", type: "metric", width: 2 },
      { key: "ai", label: "AI 状态", type: "badge", width: 4 },
      { key: "status", label: "同步", type: "badge", width: 3 },
      { key: "created", label: "时间", type: "muted", width: 3 },
    ],
    seed: [
      { id: "rec1", title: "青岛羽羽中心 3号场 · 对抗赛", court: "青岛羽羽中心", duration: "07:06", markers: 3, ai: "AI 已排队", status: "本地已保存", created: "今天 10:20" },
      { id: "rec2", title: "反手接杀专项", court: "市北运动公园", duration: "05:18", markers: 1, ai: "AI 已完成", status: "已同步", created: "昨天 19:42" },
      { id: "rec3", title: "深圳湾夜场男双", court: "深圳湾体育中心", duration: "18:32", markers: 6, ai: "等待上传", status: "上传失败", created: "周日 21:10" },
      { id: "rec4", title: "朝阳全民健身中心训练", court: "朝阳全民健身中心", duration: "09:44", markers: 0, ai: "处理中", status: "上传中", created: "周六 16:05" },
    ],
  },

  highlights: {
    statusKey: "status",
    actions: [
      { label: "发布", value: "已发布", tone: "ok" },
      { label: "退回", value: "待复核", tone: "warn" },
      { label: "下架", value: "已下架", tone: "danger" },
    ],
    filters: [ALL, { label: "待复核", field: "status", value: "待复核" }, { label: "已生成", field: "status", value: "已生成" }, { label: "已发布", field: "status", value: "已发布" }, { label: "导出失败", field: "status", value: "导出失败" }],
    columns: [
      { key: "title", label: "高光", type: "primary", width: 7 },
      { key: "type", label: "类型", type: "tags", width: 3 },
      { key: "source", label: "来源录像", type: "muted", width: 6 },
      { key: "score", label: "评分", type: "metric", width: 2 },
      { key: "export", label: "导出", type: "badge", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "hi1", title: "连续防守后反杀", type: "多拍", source: "青岛羽羽中心 3号场", score: "91", export: "已导出", status: "已生成" },
      { id: "hi2", title: "网前封网 8 秒", type: "杀球", source: "反手接杀专项", score: "87", export: "排队中", status: "待复核" },
      { id: "hi3", title: "男双夜场集锦", type: "比赛集锦", source: "深圳湾夜场男双", score: "—", export: "导出失败", status: "导出失败" },
      { id: "hi4", title: "混双防守质量拉满", type: "防守", source: "朝阳全民健身中心训练", score: "94", export: "已导出", status: "已发布" },
    ],
  },

  storage: {
    statusKey: "status",
    actions: [
      { label: "重新校验", value: "校验中", tone: "warn" },
      { label: "标记正常", value: "正常", tone: "ok" },
      { label: "隔离", value: "已隔离", tone: "danger" },
    ],
    filters: [ALL, { label: "正常", field: "status", value: "正常" }, { label: "校验中", field: "status", value: "校验中" }, { label: "上传失败", field: "status", value: "上传失败" }, { label: "已隔离", field: "status", value: "已隔离" }],
    columns: [
      { key: "bucket", label: "存储域", type: "primary", width: 5 },
      { key: "asset", label: "资产", type: "text", width: 6 },
      { key: "size", label: "大小", type: "metric", width: 3 },
      { key: "owner", label: "归属", type: "muted", width: 4 },
      { key: "policy", label: "策略", type: "tags", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "st1", bucket: "local-device", asset: "青岛对抗赛.mov", size: "428MB", owner: "教练 Lina", policy: "本机", status: "正常" },
      { id: "st2", bucket: "kwils-beta-video", asset: "深圳夜场.mp4", size: "1.8GB", owner: "羽神阿凯", policy: "云端 Beta", status: "上传失败" },
      { id: "st3", bucket: "kwils-derived", asset: "防守反击_1080p.mp4", size: "74MB", owner: "鱼跃的老王", policy: "导出件", status: "正常" },
      { id: "st4", bucket: "kwils-beta-video", asset: "unknown-temp-part", size: "9MB", owner: "系统", policy: "分片", status: "已隔离" },
    ],
  },

  // ───────── 场馆 ─────────
  venues: {
    statusKey: "status",
    actions: [{ label: "停用", value: "停用", tone: "danger" }, { label: "启用", value: "营业中", tone: "ok" }],
    filters: [ALL, { label: "营业中", field: "status", value: "营业中" }, { label: "停用", field: "status", value: "停用" }],
    columns: [
      { key: "name", label: "场馆", type: "primary", width: 7 },
      { key: "city", label: "城市", type: "text", width: 3 },
      { key: "courts", label: "球场数", type: "text", width: 3 },
      { key: "active", label: "活跃用户", type: "text", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "v1", name: "青岛羽羽中心", city: "青岛", courts: 3, active: 8, status: "营业中" },
      { id: "v2", name: "朝阳全民健身中心", city: "北京", courts: 6, active: 12, status: "营业中" },
      { id: "v3", name: "成都高新体育馆", city: "成都", courts: 8, active: 5, status: "营业中" },
      { id: "v4", name: "深圳湾体育中心", city: "深圳", courts: 10, active: 0, status: "停用" },
    ],
  },

  devices: {
    statusKey: "status",
    actions: [{ label: "重启", value: "在线", tone: "ok" }, { label: "标记离线", value: "离线", tone: "danger" }],
    filters: [ALL, { label: "在线", field: "status", value: "在线" }, { label: "离线", field: "status", value: "离线" }],
    columns: [
      { key: "name", label: "设备", type: "primary", width: 5 },
      { key: "venue", label: "场馆", type: "text", width: 5 },
      { key: "type", label: "类型", type: "tags", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
      { key: "heartbeat", label: "最后心跳", type: "muted", width: 4 },
    ],
    seed: [
      { id: "dev1", name: "CAM-3A 主机位", venue: "青岛羽羽中心", type: "摄像机", status: "在线", heartbeat: "12 秒前" },
      { id: "dev2", name: "CAM-3B 副机位", venue: "青岛羽羽中心", type: "摄像机", status: "在线", heartbeat: "8 秒前" },
      { id: "dev3", name: "CAM-6A", venue: "朝阳全民健身中心", type: "摄像机", status: "离线", heartbeat: "2 小时前" },
      { id: "dev4", name: "边缘盒子 EB-01", venue: "成都高新体育馆", type: "边缘计算", status: "在线", heartbeat: "20 秒前" },
    ],
  },

  courts: {
    statusKey: "status",
    actions: [{ label: "置为维护", value: "维护中", tone: "warn" }, { label: "置为可用", value: "空闲", tone: "ok" }],
    filters: [ALL, { label: "空闲", field: "status", value: "空闲" }, { label: "使用中", field: "status", value: "使用中" }, { label: "维护中", field: "status", value: "维护中" }],
    columns: [
      { key: "name", label: "球场", type: "primary", width: 5 },
      { key: "venue", label: "场馆", type: "text", width: 6 },
      { key: "today", label: "今日排期", type: "text", width: 4 },
      { key: "calibrated", label: "校准", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "ct1", name: "1 号场", venue: "青岛羽羽中心", today: "6 场", calibrated: "已校准", status: "使用中" },
      { id: "ct2", name: "2 号场", venue: "青岛羽羽中心", today: "4 场", calibrated: "已校准", status: "空闲" },
      { id: "ct3", name: "3 号场", venue: "青岛羽羽中心", today: "8 场", calibrated: "已校准", status: "使用中" },
      { id: "ct4", name: "5 号场", venue: "朝阳全民健身中心", today: "0 场", calibrated: "未校准", status: "维护中" },
    ],
  },

  // ───────── 审核 ─────────
  "content-review": {
    statusKey: "status",
    actions: [{ label: "通过", value: "已通过", tone: "ok" }, { label: "拒绝", value: "已拒绝", tone: "danger" }],
    filters: [ALL, { label: "待审", field: "status", value: "待审核" }, { label: "已通过", field: "status", value: "已通过" }, { label: "已拒绝", field: "status", value: "已拒绝" }],
    columns: [
      { key: "content", label: "内容", type: "primary", width: 8 },
      { key: "type", label: "类型", type: "tags", width: 3 },
      { key: "risk", label: "风险", type: "badge", width: 3 },
      { key: "submitted", label: "提交时间", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "cr1", content: "高光:这拍网前封得太干净了", type: "高光", risk: "低", submitted: "10:02", status: "待审核" },
      { id: "cr2", content: "帖子:线下交易请加微信 xxx", type: "帖子", risk: "高", submitted: "09:55", status: "待审核" },
      { id: "cr3", content: "装备测评:某品牌球拍开箱", type: "装备", risk: "低", submitted: "09:40", status: "已通过" },
      { id: "cr4", content: "教学:疑似搬运他人课程", type: "教学", risk: "中", submitted: "09:20", status: "待审核" },
    ],
  },

  "report-handling": {
    statusKey: "status",
    actions: [{ label: "处理中", value: "处理中", tone: "warn" }, { label: "结案", value: "已结案", tone: "ok" }],
    filters: [ALL, { label: "待处理", field: "status", value: "待处理" }, { label: "处理中", field: "status", value: "处理中" }, { label: "已结案", field: "status", value: "已结案" }],
    columns: [
      { key: "subject", label: "举报", type: "primary", width: 7 },
      { key: "severity", label: "严重度", type: "badge", width: 3 },
      { key: "handler", label: "处理人", type: "text", width: 4 },
      { key: "action", label: "处置", type: "muted", width: 4 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "rh1", subject: "诈骗帖:线下交易诈骗", severity: "高", handler: "审核员-王", action: "删帖 + 封号", status: "处理中" },
      { id: "rh2", subject: "辱骂评论举报 ×3", severity: "中", handler: "审核员-李", action: "警告", status: "待处理" },
      { id: "rh3", subject: "盗用视频侵权", severity: "中", handler: "审核员-王", action: "下架内容", status: "已结案" },
      { id: "rh4", subject: "垃圾广告刷屏", severity: "低", handler: "—", action: "—", status: "待处理" },
    ],
  },

  // ───────── 系统 / 发布验收 ─────────
  "system-settings": {
    statusKey: "status",
    actions: [
      { label: "启用", value: "已启用", tone: "ok" },
      { label: "暂停", value: "已暂停", tone: "warn" },
      { label: "锁定", value: "已锁定", tone: "danger" },
    ],
    filters: [ALL, { label: "已启用", field: "status", value: "已启用" }, { label: "Beta", field: "stage", value: "Beta" }, { label: "Mock", field: "stage", value: "Mock" }, { label: "已锁定", field: "status", value: "已锁定" }],
    columns: [
      { key: "key", label: "配置", type: "primary", width: 6 },
      { key: "stage", label: "阶段", type: "tags", width: 3 },
      { key: "value", label: "值", type: "text", width: 5 },
      { key: "owner", label: "负责人", type: "muted", width: 4 },
      { key: "risk", label: "风险", type: "badge", width: 3 },
      { key: "status", label: "状态", type: "badge", width: 3 },
    ],
    seed: [
      { id: "sys1", key: "Private Beta Gate", stage: "真实", value: "强制开启", owner: "发布负责人", risk: "低", status: "已锁定" },
      { id: "sys2", key: "Cloud AI Provider", stage: "真实 API-ready", value: "显式配置后启用", owner: "AI 工程", risk: "中", status: "已启用" },
      { id: "sys3", key: "Payment Provider", stage: "范围排除", value: "本次不接真实支付", owner: "产品", risk: "低", status: "范围排除" },
      { id: "sys4", key: "Admin Dev Accounts", stage: "Mock", value: "开发环境限定", owner: "后台", risk: "中", status: "已启用" },
    ],
  },

  "release-check": {
    statusKey: "status",
    actions: [
      { label: "通过", value: "通过", tone: "ok" },
      { label: "标记 P1", value: "P1 跟进", tone: "warn" },
      { label: "阻塞", value: "P0 阻塞", tone: "danger" },
    ],
    filters: [ALL, { label: "通过", field: "status", value: "通过" }, { label: "P0", field: "priority", value: "P0" }, { label: "P1", field: "priority", value: "P1" }, { label: "Blocked", field: "status", value: "P0 阻塞" }],
    columns: [
      { key: "area", label: "范围", type: "primary", width: 5 },
      { key: "check", label: "检查项", type: "text", width: 7 },
      { key: "priority", label: "优先级", type: "badge", width: 2 },
      { key: "state", label: "真实状态", type: "tags", width: 3 },
      { key: "owner", label: "责任人", type: "muted", width: 4 },
      { key: "status", label: "结论", type: "badge", width: 3 },
    ],
    seed: [
      { id: "rc1", area: "Website", check: "Opening 与 Beta Gate 保护", priority: "P0", state: "真实 API-ready", owner: "Website", status: "通过" },
      { id: "rc2", area: "iOS", check: "Capture 保存后进入 Replay/AI 队列", priority: "P0", state: "本地可用", owner: "iOS", status: "通过" },
      { id: "rc3", area: "AI", check: "云端 Provider 凭据与真实模型准确率", priority: "P1", state: "真实 API-ready", owner: "AI", status: "P1 跟进" },
      { id: "rc4", area: "Payment", check: "真实支付与会员扣费", priority: "N/A", state: "本次范围排除", owner: "产品", status: "范围排除" },
      { id: "rc5", area: "Admin", check: "核心模块状态表与操作反馈", priority: "P0", state: "真实 API-ready", owner: "后台", status: "通过" },
    ],
  },
};

export function getResource(slug: string): ResourceConfig | undefined {
  return RESOURCES[slug];
}
