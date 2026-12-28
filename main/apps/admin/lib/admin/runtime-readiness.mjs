// 运行环境与发布预检纯逻辑:把"Admin 是否连上真实后端 / 内部令牌是否配置 / 探活 /
// release-check 是否真实持久化 / 发布证据 accepted 门禁 / SSE / 对象存储"汇总成
// 给非技术管理员看得懂的诊断结构(缺什么、影响什么、怎么修)。
//
// 设计约束:
// - 纯函数,入参只接收非敏感布尔/数字/host 字符串;输出绝不含任何 secret 值。
// - 不重复造状态判定:数据来源由调用方复用 eventsConfigured / getReleaseEvidenceGate /
//   getReleaseCheckItems / getRuntimeHealth 收集后传入。

const PASS = "pass";
const WARN = "warn";
const FAIL = "fail";
const UNKNOWN = "unknown";
const INTERNAL_TOKEN_PLACEHOLDER = "<same-internal-token-as-node>";

export function buildRuntimeReadiness(input = {}) {
  const {
    baseConfigured = false,
    baseHost = "",
    tokenConfigured = false,
    nodeReachable = false,
    releaseItemsLive = false,
    historyReadable = null,
    evidenceAccepted = false,
    acceptedCount = 0,
    sseConfigured = false,
    ossConfigured = null,
    storageQuotaBytes = null,
    liveRelay = null,
  } = input;

  const envReady = baseConfigured && tokenConfigured;
  const checks = [];

  checks.push({
    id: "node-base",
    label: "Node API Base 已配置",
    status: baseConfigured ? PASS : FAIL,
    detail: baseConfigured
      ? `已配置:${baseHost || "(host 已设置)"}(仅显示 host,不含敏感参数)。`
      : "未配置 KWILS_API_BASE_URL,后台只能显示演示数据。",
    fix: baseConfigured ? "" : "在部署平台为 admin 配置 KWILS_API_BASE_URL=你的 Node API 域名。",
  });

  checks.push({
    id: "internal-token",
    label: "内部令牌已配置",
    status: tokenConfigured ? PASS : FAIL,
    detail: tokenConfigured
      ? "后台内部令牌已配置(只显示 configured,绝不显示值)。"
      : "未配置后台内部令牌,无法以管理员身份访问 Node 内部接口。",
    fix: tokenConfigured ? "" : "在 Admin 部署环境配置后台内部令牌,值需与 Node 端完全一致。",
  });

  checks.push({
    id: "node-reachable",
    label: "Admin → Node 探活",
    status: !envReady ? FAIL : nodeReachable ? PASS : FAIL,
    detail: !envReady
      ? "未配齐 base + 内部令牌,无法探活真实后端。"
      : nodeReachable
        ? "已成功连接 Node 后端,媒体/发布数据读取真实数据。"
        : "已配置但探活失败:请确认 Node 服务在运行、域名可达、内部令牌两端一致。",
    fix: !envReady ? "先配齐 Node API Base + 后台内部令牌。" : nodeReachable ? "" : "检查 Node 是否运行、网络可达、令牌是否一致。",
  });

  checks.push({
    id: "release-items",
    label: "发布检查单项来自真实后端",
    status: releaseItemsLive ? PASS : FAIL,
    detail: releaseItemsLive
      ? "发布检查单项来自真实后端(SQLite),编辑会落库并记审计历史。"
      : "发布检查单项仍是演示种子(mock),保存不会落库。",
    fix: releaseItemsLive ? "" : "连接真实后端后,发布检查单项即来自 SQLite 并可审计。",
  });

  checks.push({
    id: "release-history",
    label: "发布检查审计历史可读",
    status: historyReadable === true ? PASS : historyReadable === false ? WARN : UNKNOWN,
    detail: historyReadable === true
      ? "单项审计历史可正常读取(append-only)。"
      : historyReadable === false
        ? "审计历史读取失败,请检查后端。"
        : "未连真实后端,审计历史暂不可读。",
    fix: historyReadable === true ? "" : "连接真实后端后即可读取每个单项的修改历史。",
  });

  checks.push({
    id: "evidence-gate",
    label: "发布证据已审批通过(accepted)",
    status: evidenceAccepted ? PASS : FAIL,
    detail: evidenceAccepted
      ? `found:已有 ${acceptedCount} 条被接受(accepted)的发布证据归档。`
      : "missing:尚无被接受(accepted)的发布证据归档,RC 不可通过。",
    fix: evidenceAccepted ? "" : "在「媒体控制台 → 发布证据」归档并审批通过(accepted)。",
  });

  checks.push({
    id: "sse",
    label: "实时事件(SSE)可用",
    status: sseConfigured ? PASS : WARN,
    detail: sseConfigured
      ? "实时事件已配置,后台可近实时收到任务状态更新。"
      : "实时事件未配置;不影响数据正确性,媒体页仍可手动刷新查看最新状态。",
    fix: sseConfigured ? "" : "配齐同一组 base + 内部令牌即可启用 SSE(可选)。",
  });

  checks.push({
    id: "storage-oss",
    label: "对象存储(OSS)已配置",
    status: ossConfigured === true ? PASS : ossConfigured === false ? WARN : UNKNOWN,
    detail: ossConfigured === true
      ? `对象存储已在 Node 端配置${storageQuotaBytes ? `,单用户配额约 ${formatGB(storageQuotaBytes)}` : ""}。`
      : ossConfigured === false
        ? "对象存储未配置:上传走本地/no-op,生产前需在 Node 端配置 OSS。"
        : "未连真实后端,无法探测对象存储配置。",
    fix: ossConfigured === true ? "" : "在 Node 端(非浏览器)配置对象存储 region / bucket / access key。",
  });

  // 直播中继生产可用性(仅当传入 liveRelay 时纳入)。诊断只证明配置显式性 + 接口挂载,
  // 不证明真机 RTMP/SRS/DVR 全链路可用。
  if (liveRelay && typeof liveRelay === "object") {
    if (liveRelay.live === false) {
      checks.push({
        id: "live-relay",
        label: "直播中继生产可用性",
        status: UNKNOWN,
        detail: "未连真实后端,无法读取直播中继诊断。",
        fix: "配齐 base + 内部令牌后再读取直播中继 readiness。",
      });
    } else {
      const status = liveRelay.overall === "READY" ? PASS : liveRelay.overall === "WARN" ? WARN : FAIL;
      const hostText = liveRelay.publicRtmpHostDisplay ? `(host:${liveRelay.publicRtmpHostDisplay})` : "";
      checks.push({
        id: "live-relay",
        label: "直播中继生产可用性",
        status,
        detail: status === PASS
          ? `直播中继配置显式且接口已挂载${hostText};仍需真机 RTMP/SRS/DVR/存储全链路验证。`
          : liveRelay.usesDefaultRtmpHost
            ? `PUBLIC_RTMP_HOST 未显式配置(默认 ${liveRelay.publicRtmpHostDisplay || "api.kwils.cn"});ingest 可签发 ≠ 真实 SRS/RTMP 可用。`
            : (liveRelay.blockers && liveRelay.blockers[0]) || (liveRelay.warnings && liveRelay.warnings[0]) || `直播中继诊断:${liveRelay.overall}。`,
        fix: (liveRelay.nextSteps && liveRelay.nextSteps[0]) || "显式配置 PUBLIC_RTMP_HOST 并部署真实 SRS,再做真机直播链路验证。",
      });
    }
  }

  const hasFail = checks.some((c) => c.status === FAIL);
  const hasWarnOrUnknown = checks.some((c) => c.status === WARN || c.status === UNKNOWN);
  const overall = hasFail ? "BLOCKED" : hasWarnOrUnknown ? "WARN" : "READY";

  const label =
    overall === "READY" ? "环境就绪 · 预检通过"
      : overall === "WARN" ? "可用 · 有提醒"
        : "未就绪 · 仍是演示/缺配置";

  const nextSteps = checks
    .filter((c) => (c.status === FAIL || c.status === WARN || c.status === UNKNOWN) && c.fix)
    .map((c) => c.fix);

  // 仅当 base / token 缺失时给出可复制 env 模板;token 用占位符,绝不输出真实值。
  const envTemplate = (!baseConfigured || !tokenConfigured)
    ? [
        "# Admin 运行环境(配置在部署平台,勿提交仓库、勿放浏览器)",
        "KWILS_API_BASE_URL=https://your-node-api.example.com",
        `ADMIN_INTERNAL_TOKEN=${INTERNAL_TOKEN_PLACEHOLDER}`,
        "# 可选:配齐上面两项即可启用 SSE 实时事件",
        "# 对象存储在 Node 端配置(非浏览器):region / bucket / access key",
      ].join("\n")
    : "";

  return { overall, label, checks, nextSteps, envTemplate };
}

function formatGB(bytes) {
  const gb = Number(bytes) / (1024 * 1024 * 1024);
  if (!Number.isFinite(gb) || gb <= 0) return "";
  return `${gb % 1 === 0 ? gb : gb.toFixed(1)} GB`;
}
