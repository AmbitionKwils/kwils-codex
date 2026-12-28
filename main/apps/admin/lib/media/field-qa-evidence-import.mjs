import { redactSecrets } from "./media-release-evidence.mjs";

export const FIELD_QA_ENVIRONMENT = "device-field-qa";

const VALID_CONCLUSIONS = new Set(["READY", "READY_WITH_WARNINGS", "BLOCKED"]);

// 把「粘贴 device-field-qa.sh 生成的 SUMMARY.md」这个动作,转成
// POST /admin/media/release-evidence 需要的请求体。纯函数,不发网络请求,
// 方便单测覆盖;真正的归档由调用方(面板组件)去 fetch。
//
// 刻意不解析/猜测 SUMMARY.md 里的整体状态——脚本自己判定的 BLOCKED/PASS 是
// "自动化阶段"的结论,不等于人工核对清单也完成了,所以 conclusion 必须由人在
// 表单里显式选择,而不是从文本正则出来的"看起来像是"。
export function buildFieldQAArchivePayload({ operator, conclusion, summaryText } = {}) {
  const text = typeof summaryText === "string" ? summaryText.trim() : "";
  if (text.length === 0) {
    return { ok: false, error: "请先粘贴 SUMMARY.md 内容。" };
  }
  const safeConclusion = VALID_CONCLUSIONS.has(conclusion) ? conclusion : "BLOCKED";
  return {
    ok: true,
    payload: {
      operator: redactSecrets(operator || "") || "未填操作人",
      environment: FIELD_QA_ENVIRONMENT,
      conclusion: safeConclusion,
      ready: safeConclusion === "READY",
      blockers: [],
      warnings: [],
      // 归档正文本身已经过 device-field-qa.sh 自身的脱敏(UDID/token/路径),
      // 这里再跑一遍 redactSecrets 防御性擦除,服务端落库前还会再脱敏一次。
      evidenceText: redactSecrets(text),
    },
  };
}
