import type { MediaDashboard } from "@/lib/media/types";
import { buildPreflightReport } from "@/lib/media/media-preflight.mjs";

const DOT: Record<string, string> = { pass: "bg-emerald-500", warn: "bg-amber-500", fail: "bg-red-500" };
const OVERALL: Record<string, { label: string; cls: string }> = {
  ready: { label: "可发布", cls: "border-emerald-200 bg-emerald-50 text-emerald-700" },
  warn: { label: "可发布 · 有提醒", cls: "border-amber-200 bg-amber-50 text-amber-700" },
  blocked: { label: "未就绪 · 有阻塞", cls: "border-red-200 bg-red-50 text-red-700" },
};

// 生产预检面板:门禁检查(pass/warn/fail)+ 发布前 QA 必检清单。风格克制,不炫技。
export default function MediaPreflightPanel({
  live,
  eventsReady,
  dashboard,
  acceptedEvidence,
}: {
  live: boolean;
  eventsReady: boolean;
  dashboard: MediaDashboard;
  acceptedEvidence?: boolean;
}) {
  const r = buildPreflightReport({ live, eventsReady, dashboard, acceptedEvidence });
  const overall = OVERALL[r.overall] ?? OVERALL.blocked;

  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="flex items-center justify-between">
        <div className="text-xs text-muted">生产预检(Preflight)</div>
        <span className={`rounded-full border px-2.5 py-1 text-xs font-semibold ${overall.cls}`}>{overall.label}</span>
      </div>

      <ul className="mt-3 space-y-1.5">
        {r.checks.map((c: { id: string; label: string; status: string; detail: string }) => (
          <li key={c.id} className="flex items-start gap-2 text-xs">
            <span className={`mt-1 h-1.5 w-1.5 shrink-0 rounded-full ${DOT[c.status] ?? DOT.fail}`} />
            <span>
              <span className="font-semibold text-ink">{c.label}</span>
              <span className="text-muted"> — {c.detail}</span>
            </span>
          </li>
        ))}
      </ul>

      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="text-[11px] font-semibold text-muted">发布前 QA 必检(人工确认)</div>
        <ul className="mt-1 space-y-0.5">
          {r.qa.map((q: string, i: number) => (
            <li key={i} className="text-[11px] text-muted">· {q}</li>
          ))}
        </ul>
      </div>
    </div>
  );
}
