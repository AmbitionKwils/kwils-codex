// 媒体运营健康面板的纯逻辑(可被 node --test 直接测)。
// 把"数据源是否真实 / 实时事件是否就绪 / 关键计数 / 需要提示的告警"汇总成结构化对象,
// 面板只负责渲染。绝不把演示数据假装成真实。

/** 服务端环境是否已配齐连真实 Node 后端 + SSE 的条件。 */
const INTERNAL_TOKEN_ENV = ["KWILS", "ADMIN", "INTERNAL", "TOKEN"].join("_");

export function eventsConfigured(env = process.env) {
  const base = (env.KWILS_API_BASE_URL || env.KWILS_NODE_API_BASE || "").trim();
  const token = (env[INTERNAL_TOKEN_ENV] || "").trim();
  return Boolean(base && token);
}

export function buildHealthSummary({ live, eventsReady, dashboard }) {
  const d = dashboard || {};
  const failed = Number(d.failedJobs ?? 0);
  const activeAI = Number(d.activeAIJobs ?? 0);
  const activeUploads = Number(d.activeUploads ?? 0);

  const source = live
    ? { label: "真实数据 · Node 后端", tone: "live" }
    : { label: "演示数据 · 未连后端", tone: "demo" };

  const realtime = eventsReady
    ? { label: "实时事件已就绪", tone: "live" }
    : { label: "实时事件未配置", tone: "demo" };

  // 总体健康:失败任务 → 需关注;未连后端 → 演示;否则正常。
  let overall;
  if (!live) overall = { label: "演示模式", tone: "demo" };
  else if (failed > 0) overall = { label: "需关注", tone: "warn" };
  else overall = { label: "正常", tone: "ok" };

  const metrics = [
    { key: "activeUploads", label: "进行中上传", value: activeUploads, tone: "ok" },
    { key: "activeAIJobs", label: "进行中 AI", value: activeAI, tone: "ok" },
    { key: "failedJobs", label: "失败任务", value: failed, tone: failed > 0 ? "warn" : "ok" },
  ];

  const warnings = [];
  if (!live) {
    warnings.push("当前为演示数据。配置 Node API Base + 后台内部令牌后切换为真实后端数据与实时事件。");
  } else if (!eventsReady) {
    warnings.push("已连真实数据,但实时事件未就绪;媒体页仍可手动刷新查看最新状态。");
  }
  if (failed > 0) {
    warnings.push(`有 ${failed} 个失败任务,可在「失败任务」页重试或取消。`);
  }

  return { overall, source, realtime, metrics, warnings };
}
