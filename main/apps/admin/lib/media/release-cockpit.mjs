// Release-operator cockpit 纯逻辑层(无 IO):
//   1) 7 项真机 Field QA 证据的规范定义(id 与 device-field-qa.sh SUMMARY.json 一一对应);
//   2) 从操作员粘贴/归档正文(SUMMARY.md 或 SUMMARY.json)解析每一项是否已有证据;
//   3) 把"最新 device-field-qa 归档 + 审批状态"折算成每项 missing / manual_pending_review /
//      accepted / rejected / blocked;
//   4) 结论闸门:任何一项缺失时禁止 READY / READY_WITH_WARNINGS 结论(只能诚实 BLOCKED);
//   5) 生产 smoke 就绪度与源码基线状态的纯展示归约(只收布尔,不收任何值)。
// 全部为纯函数,便于单测;绝不在此层触碰 token/env 值。

export const FIELD_QA_ENVIRONMENT = "device-field-qa";

// 与 ios/KwilsApp/scripts/device-field-qa.sh 的人工清单一一对应。
// file 同脚本 evidence/ 路径;capture=操作员要拍什么;acceptance=审批人认什么。
export const FIELD_QA_REQUIRED_ITEMS = [
  {
    id: "camera-permission",
    label: "相机权限已授予",
    file: "evidence/screenshots/01-camera-permission.png",
    capture: "真机首次进录制页,系统相机权限弹窗出现或已授予的设置页截图",
    acceptance: "能看清是 Kwils App 的权限弹窗/设置项,且状态为允许",
  },
  {
    id: "capture-start",
    label: "已开始一次真实录像",
    file: "evidence/screenshots/02-capture-start.png",
    capture: "点击开始录制后,录制中状态(计时/红点)可见的截图",
    acceptance: "画面能证明录制正在进行,非模拟器",
  },
  {
    id: "capture-stop",
    label: "已停止并保存录像",
    file: "evidence/screenshots/03-capture-stop.png",
    capture: "停止后素材出现在媒体工作台素材库列表中的截图",
    acceptance: "素材标题/时长与本次录制一致",
  },
  {
    id: "live-relay-ingest",
    label: "已获取直播中继地址",
    file: "evidence/screenshots/04-live-relay-ingest.png",
    capture: "登录后点「获取中继地址并填入」,状态变为已取到/已填入的截图",
    acceptance: "状态文案为已取到/已填入,不是登录提示或失败文案",
  },
  {
    id: "upload-visible",
    label: "素材在 App 内显示已上传",
    file: "evidence/screenshots/05-upload-visible.png",
    capture: "上传同步中心该素材「已完成」(非「演示未入云」)的截图",
    acceptance: "必须是真实上传完成(有云端 remoteVideoId),演示上传不算",
  },
  {
    id: "admin-visible",
    label: "素材在后台真实可见",
    file: "evidence/screenshots/06-admin-visible.png",
    capture: "后台 录像/媒体控制台 页面里出现该素材、且「云端视频」列有 id 的截图",
    acceptance: "后台行的云端视频 id 前缀与 App 现场 QA 摘要里的 remoteVideoId 互相印证",
  },
  {
    id: "field-release-qa-summary",
    label: "现场 QA 文字摘要",
    file: "evidence/field-release-qa-summary.txt",
    capture: "App「媒体工作台 → 现场 QA」点「复制 QA 摘要」,原样粘贴保存",
    acceptance: "摘要各项与截图一致;含 remoteVideoId 时应与后台可见项对上",
  },
];

const FILE_TOKEN_BY_ID = new Map(
  FIELD_QA_REQUIRED_ITEMS.map((item) => [item.id, item.file.split("/").pop()])
);

// 解析操作员粘贴(或归档正文)的 SUMMARY.md / SUMMARY.json,判断 7 项证据各自是否已放。
// 返回 { recognized, presentIds, missingIds, unknownIds }:
//   recognized=false 表示这段文本里找不到任何一项的痕迹(粘错东西/自由文本),
//   此时不允许任何 READY 族结论——"无法确认完整性"必须按不完整处理。
export function parseFieldQAEvidenceItems(text) {
  const raw = typeof text === "string" ? text : "";
  const presentIds = [];
  const missingIds = [];
  const unknownIds = [];

  // 优先按 SUMMARY.json 解析(机器可读,状态明确)。
  try {
    const parsed = JSON.parse(raw);
    const checklist = Array.isArray(parsed?.manualChecklist) ? parsed.manualChecklist : null;
    if (checklist) {
      const byId = new Map(checklist.map((c) => [c?.id, c?.status]));
      for (const item of FIELD_QA_REQUIRED_ITEMS) {
        const status = byId.get(item.id);
        if (status === "manual") presentIds.push(item.id);
        else if (status === "blocked") missingIds.push(item.id);
        else unknownIds.push(item.id);
      }
      return { recognized: presentIds.length + missingIds.length > 0, presentIds, missingIds, unknownIds };
    }
  } catch {
    /* 不是 JSON,按 Markdown 文本解析 */
  }

  const lines = raw.split(/\r?\n/);
  for (const item of FIELD_QA_REQUIRED_ITEMS) {
    const token = FILE_TOKEN_BY_ID.get(item.id);
    const line = lines.find((l) => l.includes(token));
    if (!line) {
      unknownIds.push(item.id);
    } else if (line.includes("MANUAL")) {
      presentIds.push(item.id);
    } else if (line.includes("BLOCKED")) {
      missingIds.push(item.id);
    } else {
      // 提到了文件但没带状态标记(比如 evidence/README 片段)——按无法确认处理。
      unknownIds.push(item.id);
    }
  }
  return { recognized: presentIds.length + missingIds.length > 0, presentIds, missingIds, unknownIds };
}

// 结论闸门:缺任何一项(或整段文本无法识别)时,READY / READY_WITH_WARNINGS 都不允许,
// 只能选 BLOCKED——防止操作员把不完整的证据误标成可发布。BLOCKED 永远允许(诚实留痕)。
export function evaluateFieldQAConclusion({ parsed, conclusion } = {}) {
  const c = conclusion === "READY" || conclusion === "READY_WITH_WARNINGS" ? conclusion : "BLOCKED";
  if (c === "BLOCKED") return { allowed: true, reason: "" };
  if (!parsed || !parsed.recognized) {
    return {
      allowed: false,
      reason: "粘贴内容里识别不到 7 项证据清单(应粘贴 device-field-qa.sh 生成的 SUMMARY.md 或 SUMMARY.json 全文);无法确认完整性时只能归档为 BLOCKED。",
    };
  }
  const incomplete = [...parsed.missingIds, ...parsed.unknownIds];
  if (incomplete.length > 0) {
    const labels = incomplete
      .map((id) => FIELD_QA_REQUIRED_ITEMS.find((i) => i.id === id)?.label ?? id)
      .join("、");
    return {
      allowed: false,
      reason: `还有 ${incomplete.length} 项证据缺失或无法确认(${labels}),不能标记为 ${c};补齐后用 --resume 刷新 SUMMARY 再归档,或先诚实归档为 BLOCKED。`,
    };
  }
  return { allowed: true, reason: "" };
}

// 把"最新 device-field-qa 归档 + 其审批状态"折算成 cockpit 的每项状态。
// live=false(后端未配置)→ 全部 blocked;无归档 → 全部 missing;
// 有归档 → 证据缺失的项 missing,已放的项按归档审批状态映射:
//   pending → manual_pending_review;accepted → accepted;rejected/needs_changes → rejected。
export function buildFieldQAItemStatuses({ live = false, archives = [] } = {}) {
  const base = FIELD_QA_REQUIRED_ITEMS.map((item) => ({ ...item }));

  if (!live) {
    return {
      source: "unconfigured",
      archiveId: null,
      reviewDecision: null,
      items: base.map((item) => ({
        ...item,
        status: "blocked",
        detail: "后端未配置,无法读取 Field QA 归档;配置 Node API Base + 内部令牌后可见真实状态。",
      })),
    };
  }

  const fieldQA = (Array.isArray(archives) ? archives : [])
    .filter((a) => a?.environment === FIELD_QA_ENVIRONMENT)
    .sort((a, b) => String(b?.archived_at ?? "").localeCompare(String(a?.archived_at ?? "")));
  const latest = fieldQA[0];

  if (!latest) {
    return {
      source: "none",
      archiveId: null,
      reviewDecision: null,
      items: base.map((item) => ({
        ...item,
        status: "missing",
        detail: "尚无 device-field-qa 归档。跑 npm run ios:field-qa,补齐证据后在媒体控制台「Field QA 证据导入」归档。",
      })),
    };
  }

  const parsed = parseFieldQAEvidenceItems(String(latest.evidence_text ?? ""));
  const decision = latest.review_decision ?? "pending";
  const presentStatus =
    decision === "accepted" ? "accepted" : decision === "pending" ? "manual_pending_review" : "rejected";
  const presentDetail =
    decision === "accepted"
      ? "证据已归档并被审批 accepted。"
      : decision === "pending"
        ? "证据已归档,等待审批人在媒体控制台「最近归档记录」里判定。"
        : `归档被审批人标记为 ${decision === "needs_changes" ? "需修改" : "退回"},需按审批意见重新补证并归档。`;

  return {
    source: "archive",
    archiveId: latest.id ?? null,
    reviewDecision: decision,
    items: base.map((item) => {
      if (parsed.presentIds.includes(item.id)) {
        return { ...item, status: presentStatus, detail: presentDetail };
      }
      return {
        ...item,
        status: "missing",
        detail: `最新归档(#${String(latest.id ?? "").slice(0, 8)})里该项仍无证据:${item.capture};存到 ${item.file} 后 --resume 刷新并重新归档。`,
      };
    }),
  };
}

// RC Overall(ready/warn/blocked)→ cockpit 大标签。不重算门禁,只做展示映射。
export function cockpitOverallLabel(overall) {
  if (overall === "ready") return { code: "READY", label: "READY", tone: "ok" };
  if (overall === "warn") return { code: "READY_WITH_WARNINGS", label: "READY_WITH_WARNINGS", tone: "warn" };
  return { code: "NOT_READY", label: "NOT READY", tone: "danger" };
}

// 生产 smoke 就绪度:只接收"是否已提供"的布尔(由服务端对 env 做存在性检查后传入),
// 绝不接收/输出任何值。命令本身在缺 env / 非 HTTPS 时会在启动浏览器前 exit 2(已验证)。
export function buildProductionSmokeReadiness({ hasBaseUrl = false, hasEmail = false, hasPassword = false, baseUrlIsHttps = null } = {}) {
  const missing = [];
  if (!hasBaseUrl) missing.push("ADMIN_BROWSER_SMOKE_BASE_URL");
  if (!hasEmail) missing.push("ADMIN_BROWSER_SMOKE_EMAIL");
  if (!hasPassword) missing.push("ADMIN_BROWSER_SMOKE_PASSWORD");
  if (missing.length > 0) {
    return {
      status: "blocked",
      detail: `未提供:${missing.join("、")}(仅检测存在性,不读取值)。命令会在浏览器启动前安全退出,不会误跑。`,
      nextAction:
        "在 shell 里带环境变量运行(不写入仓库文件):cd apps/admin && ADMIN_BROWSER_SMOKE_BASE_URL=https://<已授权后台域名> ADMIN_BROWSER_SMOKE_EMAIL=<QA账号> ADMIN_BROWSER_SMOKE_PASSWORD=<QA密码> npm run browser-smoke:production-env",
    };
  }
  if (baseUrlIsHttps === false) {
    return {
      status: "blocked",
      detail: "提供的 BASE_URL 不是 https://,命令会在浏览器启动前拒绝执行。",
      nextAction: "改用 https:// 的已授权后台地址后重跑。",
    };
  }
  return {
    status: "ready_to_run",
    detail: "三个运行时变量均已提供(仅存在性检查)。这只代表可以运行,不代表生产验证已通过。",
    nextAction: "cd apps/admin && npm run browser-smoke:production-env,并把脱敏结果归档进发布证据。",
  };
}

// 源码基线状态:输入为服务端 fs 探测结果的布尔(不执行 git 命令)。
export function interpretSourceControl({ repoDetected = false, hasCommits = null } = {}) {
  if (!repoDetected) {
    return {
      status: "unknown",
      detail: "当前进程无法探测仓库(.git 不可见);源码基线状态以 docs/KWILS_FIRST_BASELINE_COMMIT_MANIFEST.md 为准。",
    };
  }
  if (hasCommits === false) {
    return {
      status: "warning",
      detail: "仓库尚无任何提交(全树 untracked)——无回滚点、无法 review diff。首次基线提交需用户按 manifest 亲自执行,本系统不会代为 commit。",
    };
  }
  if (hasCommits === true) {
    return { status: "ok", detail: "仓库已有提交基线。" };
  }
  return { status: "unknown", detail: "无法确认提交状态;以 manifest 文档为准。" };
}
