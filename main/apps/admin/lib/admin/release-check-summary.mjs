// 发布检查(RC)整页结论纯逻辑:把"发布证据 accepted 门禁"与 RC 各检查项折叠成一个
// 整页总判断。门禁未通过(missing/blocked)时,整页一律 blocked,绝不显示"全部通过";
// 门禁通过时,整页结论按原有 RC 行(P0 阻塞 / P1 跟进 / 通过)计算。
//
// 入参:
//   gate: releaseEvidenceGateItem() 的结果 { id,label,status:"pass"|"blocked",detail,acceptedCount }
//   rows: release-check 资源行(含 status 字段,如 "通过" / "P1 跟进" / "P0 阻塞" / "范围排除")

const ROW_BLOCK_STATUS = "P0 阻塞";
const ROW_WARN_STATUS = "P1 跟进";
const ROW_PASS_STATUS = "通过";

export function buildReleaseCheckSummary({ gate, rows = [] } = {}) {
  const safeGate = gate || { status: "blocked", acceptedCount: 0, detail: "" };
  const gateBlocked = safeGate.status !== "pass";

  const list = Array.isArray(rows) ? rows : [];
  const rowBlocked = list.filter((r) => r && r.status === ROW_BLOCK_STATUS).length;
  const rowWarn = list.filter((r) => r && r.status === ROW_WARN_STATUS).length;
  const rowPass = list.filter((r) => r && r.status === ROW_PASS_STATUS).length;

  const blockers = [];
  if (gateBlocked) {
    blockers.push("发布证据未被 accepted,RC 不可通过。");
  }
  if (rowBlocked > 0) {
    blockers.push(`有 ${rowBlocked} 项 P0 阻塞检查未通过。`);
  }

  const warnings = [];
  if (rowWarn > 0) {
    warnings.push(`有 ${rowWarn} 项 P1 跟进。`);
  }

  // 整页总判断:门禁未通过或存在 P0 阻塞 → blocked;否则有 P1 → warn;否则 ready。
  const overall = blockers.length > 0 ? "blocked" : warnings.length > 0 ? "warn" : "ready";

  const label =
    overall === "blocked"
      ? "未通过 · 不可发布"
      : overall === "warn"
        ? "有 P1 跟进 · 暂不发布"
        : "RC 通过 · 可进入下一步";

  return {
    overall, // "blocked" | "warn" | "ready"
    label,
    canRelease: overall === "ready",
    gateBlocked,
    blockers,
    warnings,
    acceptedCount: Number(safeGate.acceptedCount) || 0,
    counts: { rowBlocked, rowWarn, rowPass, total: list.length },
  };
}
