import {
  getRuntimeHealth,
  getReleaseEvidenceGate,
  getReleaseCheckItems,
  listReleaseCheckItemHistory,
  getLiveRelayReadiness,
} from "@/lib/media/remote";
import { eventsConfigured } from "@/lib/media/media-health.mjs";
import { buildRuntimeReadiness } from "@/lib/admin/runtime-readiness.mjs";
import { buildRuntimeReadinessEvidence, buildRuntimeReadinessArchivePayload } from "@/lib/admin/runtime-readiness-evidence.mjs";
import RuntimeEvidenceActions from "./RuntimeEvidenceActions";

// 运行环境与发布预检面板(服务端渲染):一眼看懂"为什么还是演示数据、下一步配什么"。
// 复用 getRuntimeHealth / getReleaseEvidenceGate / getReleaseCheckItems / eventsConfigured,
// 纯判定逻辑在 buildRuntimeReadiness;输出只含非敏感布尔/host,绝不下发任何 secret。
const OVERALL = {
  READY: { cls: "border-emerald-200 bg-emerald-50", text: "text-emerald-800", chip: "border-emerald-200 bg-white text-emerald-700" },
  WARN: { cls: "border-amber-200 bg-amber-50", text: "text-amber-800", chip: "border-amber-200 bg-white text-amber-700" },
  BLOCKED: { cls: "border-red-200 bg-red-50", text: "text-red-800", chip: "border-red-200 bg-white text-red-700" },
};

const DOT: Record<string, string> = {
  pass: "bg-emerald-500",
  warn: "bg-amber-500",
  fail: "bg-red-500",
  unknown: "bg-slate-400",
};

const STATUS_LABEL: Record<string, string> = {
  pass: "通过",
  warn: "提醒",
  fail: "缺失",
  unknown: "未知",
};

const RELAY_TONE = {
  READY: "border-emerald-200 bg-emerald-50 text-emerald-800",
  WARN: "border-amber-200 bg-amber-50 text-amber-800",
  BLOCKED: "border-red-200 bg-red-50 text-red-800",
};

export default async function RuntimeReadinessPanel() {
  const [health, gate, items, liveRelay] = await Promise.all([
    getRuntimeHealth(),
    getReleaseEvidenceGate(),
    getReleaseCheckItems(),
    getLiveRelayReadiness(),
  ]);

  // 审计历史是否可读:仅在已连真实后端且有单项时探测一次。
  let historyReadable: boolean | null = null;
  if (items.live && items.rows.length > 0) {
    const probe = await listReleaseCheckItemHistory(String(items.rows[0].id));
    historyReadable = probe.ok;
  }

  const report = buildRuntimeReadiness({
    baseConfigured: health.baseConfigured,
    baseHost: health.baseHost,
    tokenConfigured: health.tokenConfigured,
    nodeReachable: health.live,
    releaseItemsLive: items.live,
    historyReadable,
    evidenceAccepted: gate.hasAccepted,
    acceptedCount: gate.acceptedCount,
    sseConfigured: eventsConfigured(),
    ossConfigured: health.live ? health.ossConfigured : null,
    storageQuotaBytes: health.storageQuotaBytes,
    liveRelay,
  });

  const v = OVERALL[report.overall] ?? OVERALL.BLOCKED;
  const evidence = buildRuntimeReadinessEvidence(report);
  const archivePayload = buildRuntimeReadinessArchivePayload(evidence);

  return (
    <div className={`rounded-2xl border p-5 shadow-sm ${v.cls}`}>
      <div className="flex items-center justify-between gap-3">
        <div>
          <div className="text-xs text-muted">运行环境与发布预检(Runtime Readiness)</div>
          <div className={`mt-0.5 text-base font-black ${v.text}`}>{report.label}</div>
        </div>
        <span className={`rounded-full border px-2.5 py-1 text-xs font-semibold ${v.chip}`}>{report.overall}</span>
      </div>

      <div className={`mt-4 rounded-xl border p-3 ${liveRelay.live ? RELAY_TONE[liveRelay.overall] : "border-slate-200 bg-white/75 text-slate-700"}`}>
        <div className="flex flex-wrap items-center gap-2">
          <div className="text-sm font-black">Live Relay Readiness</div>
          <span className="rounded-full border border-current/20 bg-white/70 px-2 py-0.5 text-[10px] font-semibold">
            {liveRelay.live ? liveRelay.overall : "UNCONFIGURED"}
          </span>
          <span className="text-[11px] opacity-80">
            host:{liveRelay.publicRtmpHostDisplay || "未读取"}
          </span>
        </div>
        <div className="mt-2 grid gap-2 text-[11px] sm:grid-cols-4">
          <span>RTMP Host:{liveRelay.rtmpHostConfiguredExplicitly ? "显式配置" : liveRelay.live ? "默认值风险" : "未读取"}</span>
          <span>SRS/RTMP:{liveRelay.ingestRouteAvailable && liveRelay.restreamRouteAvailable ? "接口挂载" : "未确认"}</span>
          <span>DVR Hook:{liveRelay.dvrHookRouteAvailable ? "接口挂载" : "未确认"}</span>
          <span>Storage:{liveRelay.storageConfigured ? "已配置" : liveRelay.live ? "未配置/需核验" : "未读取"}</span>
        </div>
        <p className="mt-2 text-[11px] opacity-80">
          {liveRelay.live
            ? (liveRelay.blockers[0] || liveRelay.warnings[0] || "配置显式性与接口挂载已通过自动诊断;仍需真机 RTMP/SRS/DVR/存储全链路验证。")
            : "后台未连真实 Node,无法读取直播中继诊断;不视为可用。"}
        </p>
        {(liveRelay.nextSteps[0] || !liveRelay.live) && (
          <p className="mt-1 text-[11px] opacity-75">
            下一步:{liveRelay.nextSteps[0] || "配置 Admin base + 内部令牌后重新读取 readiness。"}
          </p>
        )}
      </div>

      <ul className="mt-4 space-y-2">
        {report.checks.map((c) => (
          <li key={c.id} className="rounded-xl border border-black/5 bg-white/70 p-3">
            <div className="flex items-center gap-2">
              <span className={`h-2 w-2 shrink-0 rounded-full ${DOT[c.status] ?? DOT.unknown}`} />
              <span className="text-sm font-semibold text-ink">{c.label}</span>
              <span className="ml-auto rounded-full border border-black/10 bg-white px-2 py-0.5 text-[10px] font-semibold text-muted">
                {STATUS_LABEL[c.status] ?? c.status}
              </span>
            </div>
            <p className="mt-1 text-[11px] text-ink/75">{c.detail}</p>
            {c.fix ? <p className="mt-0.5 text-[11px] text-muted">修复:{c.fix}</p> : null}
          </li>
        ))}
      </ul>

      {report.nextSteps.length > 0 && (
        <div className="mt-4 rounded-xl border border-black/5 bg-white/70 p-3">
          <div className="text-xs font-semibold text-ink">下一步操作</div>
          <ol className="mt-1 list-decimal space-y-0.5 pl-5 text-[11px] text-ink/80">
            {report.nextSteps.map((s, i) => (
              <li key={i}>{s}</li>
            ))}
          </ol>
        </div>
      )}

      {report.envTemplate && (
        <div className="mt-4">
          <div className="text-xs font-semibold text-ink">可复制 env 模板(token 用占位符,勿填真实值到仓库/浏览器)</div>
          <textarea
            aria-label="运行环境 env 模板"
            className="mt-1 h-32 w-full resize-none rounded-xl border border-black/10 bg-white p-3 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
            readOnly
            value={report.envTemplate}
          />
        </div>
      )}

      <RuntimeEvidenceActions
        markdown={evidence.markdown}
        json={evidence.json}
        conclusion={evidence.conclusion}
        generatedAt={evidence.generatedAt}
        archivePayload={archivePayload}
      />

      <p className="mt-3 text-[11px] text-muted">
        说明:本面板是运行环境诊断/发布预检入口,READY 仅代表诊断项满足,不代表生产已配置或可对外发布;
        发布门禁仍需真实设备 QA 与生产环境/SSE/存储核验。
      </p>
    </div>
  );
}
