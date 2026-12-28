import { getReleaseEvidenceGate, getReleaseCheckItems, listReleaseEvidence } from "@/lib/media/remote";
import { releaseEvidenceGateItem } from "@/lib/media/media-preflight.mjs";
import { buildReleaseCheckSummary } from "@/lib/admin/release-check-summary.mjs";
import { buildRuntimeReadinessProvenance } from "@/lib/admin/runtime-readiness-provenance.mjs";
import { listRows } from "@/lib/admin/store";

const PROVENANCE_TONE: Record<string, string> = {
  muted: "border-slate-200 bg-slate-50 text-slate-600",
  warn: "border-amber-200 bg-amber-50 text-amber-700",
  info: "border-sky-200 bg-sky-50 text-sky-700",
  ok: "border-emerald-200 bg-emerald-50 text-emerald-700",
  danger: "border-red-200 bg-red-50 text-red-700",
};

// 系统「发布检查」页的整页发布结论(服务端渲染):
// 把"发布证据 accepted 门禁"与 RC 各检查项折叠成整页总判断 —— 门禁 missing/blocked 时
// 整页一律 blocked,绝不显示"全部通过"。token 仅在 remote 服务端注入,绝不进浏览器。
const OVERALL = {
  blocked: { label: "未通过 · 不可发布", cls: "border-red-200 bg-red-50", dot: "bg-red-500", text: "text-red-800", chip: "border-red-200 bg-white text-red-700" },
  warn: { label: "有 P1 跟进 · 暂不发布", cls: "border-amber-200 bg-amber-50", dot: "bg-amber-500", text: "text-amber-800", chip: "border-amber-200 bg-white text-amber-700" },
  ready: { label: "RC 通过 · 可进入下一步", cls: "border-emerald-200 bg-emerald-50", dot: "bg-emerald-500", text: "text-emerald-800", chip: "border-emerald-200 bg-white text-emerald-700" },
};

export default async function ReleaseCheckGate() {
  const gate = await getReleaseEvidenceGate();
  const gateItem = releaseEvidenceGateItem(gate);
  // RC 行优先取真实后端;未配置时回退本地种子仅供展示(整页结论仍被门禁压住)。
  const items = await getReleaseCheckItems();
  const rows = items.live ? items.rows : listRows("release-check");
  const summary = buildReleaseCheckSummary({ gate: gateItem, rows });
  const v = OVERALL[summary.overall] ?? OVERALL.blocked;
  const gatePass = gateItem.status === "pass";

  // 运行环境证据溯源(provenance):仅展示出处与审批状态,不参与门禁判断。
  const evidenceList = await listReleaseEvidence();
  const provenance = buildRuntimeReadinessProvenance(evidenceList);
  const pTone = PROVENANCE_TONE[provenance.tone] ?? PROVENANCE_TONE.muted;

  return (
    <div className={`mb-6 rounded-2xl border p-4 shadow-sm ${v.cls}`}>
      <div className="flex items-center justify-between gap-3">
        <div className="flex items-center gap-2">
          <span className={`h-2.5 w-2.5 shrink-0 rounded-full ${v.dot}`} />
          <span className={`text-sm font-black ${v.text}`}>发布结论(RC Overall):{summary.label}</span>
        </div>
        <span className={`rounded-full border px-2.5 py-1 text-xs font-semibold ${v.chip}`}>
          {summary.canRelease ? "可发布" : "不可发布"}
        </span>
      </div>

      {/* 整页阻塞原因(含发布证据门禁) */}
      {summary.blockers.length > 0 && (
        <ul className={`mt-2 space-y-0.5 text-xs ${v.text}`}>
          {summary.blockers.map((b, i) => (
            <li key={i}>· {b}</li>
          ))}
        </ul>
      )}
      {summary.warnings.length > 0 && (
        <ul className="mt-1 space-y-0.5 text-xs text-amber-700/90">
          {summary.warnings.map((w, i) => (
            <li key={i}>· {w}</li>
          ))}
        </ul>
      )}

      {/* 发布证据 accepted 门禁项明细 */}
      <div className="mt-3 flex flex-wrap items-center gap-2 border-t border-black/10 pt-3 text-xs">
        <span className="font-semibold text-ink/80">{gateItem.label}</span>
        <span
          className={`rounded-full border px-2 py-0.5 text-[11px] font-semibold ${
            gatePass ? "border-emerald-200 bg-white text-emerald-700" : "border-red-200 bg-white text-red-700"
          }`}
        >
          {gatePass ? `通过 · found(${gateItem.acceptedCount})` : "阻塞 · missing"}
        </span>
      </div>
      <p className={`mt-1 text-[11px] ${gatePass ? "text-emerald-700/90" : "text-red-700/90"}`}>{gateItem.detail}</p>
      <p className="mt-1 text-[11px] text-muted">
        统计:通过 {summary.counts.rowPass} · P1 跟进 {summary.counts.rowWarn} · P0 阻塞 {summary.counts.rowBlocked}(共 {summary.counts.total} 项)。
        发布证据须经审批接受(accepted),与「媒体控制台 → 发布证据」同步。
      </p>

      {/* 运行环境证据(Runtime Readiness Evidence)溯源:只说明出处/审批状态,不单独决定门禁 */}
      <div className="mt-3 rounded-xl border border-black/5 bg-white/70 p-3">
        <div className="flex flex-wrap items-center gap-2">
          <span className="text-xs font-semibold text-ink">运行环境证据(Runtime Readiness Evidence)</span>
          <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${pTone}`}>{provenance.label}</span>
          {provenance.archiveId ? (
            <span className="font-mono text-[10px] text-slate-400">#{provenance.archiveId.slice(0, 8)}</span>
          ) : null}
        </div>

        {provenance.status === "unconfigured" ? (
          <p className="mt-1 text-[11px] text-muted">后端未配置,无法读取运行环境归档状态。配置后端后在此显示归档/审批出处。</p>
        ) : provenance.status === "missing" ? (
          <p className="mt-1 text-[11px] text-muted">尚无运行环境归档。请在「运行环境与发布预检」生成并归档证据。</p>
        ) : (
          <div className="mt-1 space-y-0.5 text-[11px] text-ink/80">
            <div>
              结论 {provenance.conclusion ?? "—"} · {provenance.ready ? "ready ✓" : "未就绪"} · 阻塞 {provenance.blockerCount} · 警告 {provenance.warningCount}
              {provenance.operator ? ` · 归档人 ${provenance.operator}` : ""}
              {provenance.archivedAt ? ` · ${new Date(provenance.archivedAt).toLocaleString()}` : ""}
            </div>
            <div className="text-muted">
              审批:{provenance.label}
              {provenance.reviewer ? ` · ${provenance.reviewer}` : ""}
              {provenance.reviewedAt ? ` · ${new Date(provenance.reviewedAt).toLocaleString()}` : ""}
              {provenance.reviewNote ? ` · ${provenance.reviewNote}` : ""}
            </div>
            {provenance.status === "accepted" && provenance.conclusion === "BLOCKED" ? (
              <div className="text-amber-700">注意:该归档已被 accepted,但结论为 BLOCKED;发布总判断仍以发布证据门禁与 RC 行为准。</div>
            ) : null}
          </div>
        )}

        <p className="mt-2 text-[11px] text-muted">
          这是证据出处说明,不单独决定发布门禁(发布门禁仍由发布证据 accepted gate 与 RC 行决定)。
          生成与归档见 <a className="font-semibold text-sport underline" href="/admin/media/config">/admin/media/config</a>;
          审批见 <a className="font-semibold text-sport underline" href="/admin/media/dashboard">/admin/media/dashboard</a>。
        </p>
      </div>
    </div>
  );
}
