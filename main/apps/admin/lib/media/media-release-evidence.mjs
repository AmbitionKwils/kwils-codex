const STATUS_LABEL = {
  pass: "PASS",
  warn: "WARN",
  fail: "FAIL",
  pending: "PENDING",
};

export const REQUIRED_RELEASE_EVIDENCE_CHECKS = [
  {
    id: "iphone-capture-upload-ai",
    label: "iPhone 真机采集 → 上传 → AI → 后台可见",
    hint: "填写机型、网络、录像 ID、AI job ID、后台媒体页截图/时间。",
    required: true,
  },
  {
    id: "weak-network-resume",
    label: "弱网分片上传断点续传",
    hint: "填写弱网方式、暂停/恢复点、最终 uploadId 或 assetId。",
    required: true,
  },
  {
    id: "production-node-health",
    label: "生产 Node 健康检查与 admin token 守卫",
    hint: "填写健康检查时间、状态码、未授权访问被拒绝的结论；不要写 token。",
    required: true,
  },
  {
    id: "production-sse-proxy",
    label: "生产 SSE 反代不缓冲",
    hint: "填写 /api/admin/media/events 连接结果、heartbeat/更新事件是否可达。",
    required: true,
  },
  {
    id: "storage-quota",
    label: "对象存储/配额策略确认",
    hint: "填写存储后端、配额超限提示、失败时不会假装成功。",
    required: true,
  },
  {
    id: "ios-field-qa-summary",
    label: "iOS 现场 QA 摘要已复制归档",
    hint: "粘贴 App「现场 QA」摘要；不得包含密钥、token 或真实隐私数据。",
    required: true,
  },
];

function normalizeStatus(status) {
  return ["pass", "warn", "fail", "pending"].includes(status) ? status : "pending";
}

export function redactSecrets(value) {
  if (value == null) return "";
  return String(value)
    .replace(/(KWILS_ADMIN_INTERNAL_TOKEN\s*=\s*)[^\s,;]+/gi, "$1<redacted>")
    .replace(/(x-admin-token\s*[:=]\s*)[^\s,;]+/gi, "$1<redacted>")
    .replace(/(authorization\s*[:=]\s*bearer\s+)[^\s,;]+/gi, "$1<redacted>")
    .replace(/\bsk-[A-Za-z0-9_-]{8,}\b/g, "sk-<redacted>")
    .replace(/\b[A-Za-z0-9_-]{32,}\b/g, "<redacted>");
}

function manualCheckMap(manualChecks) {
  if (!manualChecks) return new Map();
  if (Array.isArray(manualChecks)) return new Map(manualChecks.map((item) => [item.id, item]));
  return new Map(Object.entries(manualChecks).map(([id, item]) => [id, { id, ...item }]));
}

function lineForCheck(check) {
  const suffix = check.evidence ? ` — ${check.evidence}` : ` — ${check.hint}`;
  return `- [${STATUS_LABEL[check.status] || "PENDING"}] ${check.label}${suffix}`;
}

export function buildReleaseEvidence({
  generatedAt = new Date().toISOString(),
  operator = "待填写",
  environment = "production",
  preflight,
  manualChecks,
} = {}) {
  const safeOperator = redactSecrets(operator) || "待填写";
  const safeEnvironment = redactSecrets(environment) || "production";
  const preflightReport = preflight || {
    ready: false,
    overall: "blocked",
    checks: [],
    blockers: ["缺少生产预检报告。"],
    warnings: [],
  };
  const manualById = manualCheckMap(manualChecks);
  const checks = REQUIRED_RELEASE_EVIDENCE_CHECKS.map((requiredCheck) => {
    const provided = manualById.get(requiredCheck.id) || {};
    return {
      ...requiredCheck,
      status: normalizeStatus(provided.status),
      evidence: redactSecrets(provided.evidence || ""),
      owner: redactSecrets(provided.owner || ""),
    };
  });

  const missingManual = checks
    .filter((check) => check.required && (check.status !== "pass" || check.evidence.trim().length === 0))
    .map((check) => {
      if (check.status !== "pass") return `${check.label}: ${check.status === "pending" ? "缺少人工证据" : `状态为 ${check.status}`}`;
      return `${check.label}: PASS 但缺少证据文本`;
    });
  const preflightBlockers = (preflightReport.blockers || []).map(redactSecrets);
  const blockers = [...preflightBlockers, ...missingManual];
  const warnings = [...(preflightReport.warnings || []).map(redactSecrets), ...checks.filter((c) => c.status === "warn").map((c) => c.label)];
  const ready = Boolean(preflightReport.ready) && blockers.length === 0;
  const conclusion = ready ? (warnings.length > 0 ? "READY_WITH_WARNINGS" : "READY") : "BLOCKED";

  const preflightLines = (preflightReport.checks || []).map((check) =>
    lineForCheck({
      label: check.label,
      status: normalizeStatus(check.status),
      evidence: redactSecrets(check.detail || ""),
      hint: "",
    }),
  );
  const manualLines = checks.map(lineForCheck);
  const blockerLines = blockers.length > 0 ? blockers.map((b) => `- ${b}`) : ["- 无阻塞项。"];
  const warningLines = warnings.length > 0 ? warnings.map((w) => `- ${w}`) : ["- 无提醒项。"];

  const copyText = [
    "Kwils 媒体发布证据",
    `生成时间: ${redactSecrets(generatedAt)}`,
    `操作人: ${safeOperator}`,
    `环境: ${safeEnvironment}`,
    `结论: ${conclusion}`,
    "",
    "自动预检",
    ...(preflightLines.length > 0 ? preflightLines : ["- [PENDING] 未生成自动预检。"]),
    "",
    "人工必填证据",
    ...manualLines,
    "",
    "阻塞项",
    ...blockerLines,
    "",
    "提醒项",
    ...warningLines,
    "",
    "发布原则",
    "- 不记录或粘贴任何真实 token、API key、用户隐私或支付/云服务密钥。",
    "- 真机 QA、生产健康检查、SSE 反代和存储配额未全部 PASS 前，不对外宣称已完成发布验收。",
  ].join("\n");

  return {
    ready,
    conclusion,
    generatedAt: redactSecrets(generatedAt),
    operator: safeOperator,
    environment: safeEnvironment,
    preflight: preflightReport,
    checks,
    blockers,
    warnings,
    copyText,
  };
}
