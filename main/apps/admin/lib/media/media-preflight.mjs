// 生产预检(Production Readiness)纯逻辑:把"能否上线/还差什么"汇总成可断言的结构。
// 不做炫技;真实门禁项(fail)阻塞,QA 必检项是人工确认清单。

export function buildPreflightReport({ live, eventsReady, dashboard, acceptedEvidence } = {}) {
  const d = dashboard || {};
  const failed = Number(d.failedJobs ?? 0);

  const checks = [
    {
      id: "node-api",
      label: "Node API 已连接(真实数据)",
      status: live ? "pass" : "fail",
      detail: live
        ? "已连真实后端,媒体页读真实数据。"
        : "未配置 KWILS_API_BASE_URL + ADMIN_INTERNAL_TOKEN,当前为演示数据。",
    },
    {
      id: "sse",
      label: "实时事件(SSE)就绪",
      status: eventsReady ? "pass" : "warn",
      detail: eventsReady
        ? "/api/admin/media/events 同源代理可用,retry/cancel/sync 近实时提示。"
        : "实时事件未配置;媒体页仍可手动刷新,不影响数据正确性。",
    },
    {
      id: "failed-jobs",
      label: "无堆积失败任务",
      status: failed === 0 ? "pass" : "warn",
      detail: failed === 0 ? "当前无失败 AI 任务。" : `有 ${failed} 个失败任务,建议在「失败任务」页处理。`,
    },
  ];

  // RC 前置条件之一:必须存在被接受(accepted)的发布证据归档。
  // 仅在调用方显式传入布尔值时纳入门禁(发布检查/媒体控制台会传;纯预检调用不传)。
  if (typeof acceptedEvidence === "boolean") {
    checks.push({
      id: "release-evidence-accepted",
      label: "发布证据已审批通过(accepted)",
      status: acceptedEvidence ? "pass" : "fail",
      detail: acceptedEvidence
        ? "已存在被接受(accepted)的发布证据归档,满足 RC 前置条件之一。"
        : "尚无被接受(accepted)的发布证据归档。下一步:跑 npm run ios:field-qa 补齐 7 项真机人工证据(相机权限/开始录像/停止保存/中继地址/上传可见/后台可见/现场 QA 摘要),在媒体控制台「Field QA 证据导入」归档,再由审批人 accepted。",
    });
  }

  // 人工必检 QA 清单(不参与门禁,但发布前需逐项确认)。
  const qa = [
    "上传:弱网分片断点续传可恢复;配额超限明确提示(不假装成功)。",
    "AI Job:后台 retry/cancel 后 App 进页/下拉/活跃轮询可同步回最新状态。",
    "录像:真实分辨率 / 会话状态可见(非固定 1080p)。",
    "Field QA:7 项真机人工证据(相机权限/开始录像/停止保存/中继地址/上传可见/后台可见/现场 QA 摘要)全部补齐并归档 accepted。",
    "安全:真实 token/密钥仅在部署平台配置,不进仓库、不进浏览器。",
  ];

  const blockers = checks.filter((c) => c.status === "fail").map((c) => c.detail);
  const warnings = checks.filter((c) => c.status === "warn").map((c) => c.detail);

  return {
    ready: blockers.length === 0,
    overall: blockers.length > 0 ? "blocked" : warnings.length > 0 ? "warn" : "ready",
    checks,
    qa,
    blockers,
    warnings,
  };
}

// 发布证据 accepted 门禁项的纯展示逻辑(供系统「发布检查」页与媒体控制台共用,避免散落)。
// 入参为 getReleaseEvidenceGate() 的结果:{ live, hasAccepted, acceptedCount }。
// 后端未配置(live=false)与无 accepted 都必须 blocked,绝不假装通过。
export function releaseEvidenceGateItem({ live = false, hasAccepted = false, acceptedCount = 0 } = {}) {
  const base = { id: "release-evidence-accepted", label: "发布证据已审批通过(accepted)" };
  if (!live) {
    return {
      ...base,
      status: "blocked",
      acceptedCount: 0,
      detail: "媒体后端未配置(缺 KWILS_API_BASE_URL + ADMIN_INTERNAL_TOKEN),无法确认发布证据审批状态;RC 不可通过。",
    };
  }
  if (!hasAccepted) {
    return {
      ...base,
      status: "blocked",
      acceptedCount: 0,
      detail: "尚无被接受(accepted)的发布证据归档,RC 不可通过。下一步:npm run ios:field-qa 补齐 7 项真机人工证据(相机权限/开始录像/停止保存/中继地址/上传可见/后台可见/现场 QA 摘要)→ 媒体控制台「Field QA 证据导入」归档 → 审批 accepted。",
    };
  }
  return {
    ...base,
    status: "pass",
    acceptedCount: Number(acceptedCount) || 0,
    detail: `已存在 ${Number(acceptedCount) || 0} 条被接受(accepted)的发布证据归档,满足该 RC 前置条件。`,
  };
}
