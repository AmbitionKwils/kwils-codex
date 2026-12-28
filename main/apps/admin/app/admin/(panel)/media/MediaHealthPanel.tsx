import type { MediaDashboard } from "@/lib/media/types";
import { buildHealthSummary } from "@/lib/media/media-health.mjs";

const TONE: Record<string, string> = {
  live: "border-emerald-200 bg-emerald-50 text-emerald-700",
  ok: "border-emerald-200 bg-emerald-50 text-emerald-700",
  demo: "border-black/10 bg-black/5 text-muted",
  warn: "border-amber-200 bg-amber-50 text-amber-700",
};

function Pill({ label, tone }: { label: string; tone: string }) {
  return (
    <span className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-xs font-medium ${TONE[tone] ?? TONE.demo}`}>
      <span className="h-1.5 w-1.5 rounded-full bg-current opacity-70" />
      {label}
    </span>
  );
}

// 媒体运营健康面板:数据源(真实/演示)、实时事件就绪、关键计数、告警。
// 风格克制(Linear/Notion 式),不做花哨 3D;绝不把演示数据假装成真实/实时。
export default function MediaHealthPanel({
  live,
  eventsReady,
  dashboard,
}: {
  live: boolean;
  eventsReady: boolean;
  dashboard: MediaDashboard;
}) {
  const h = buildHealthSummary({ live, eventsReady, dashboard });

  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <div className="text-xs text-muted">媒体运营健康(Media Operations)</div>
          <div className="mt-1.5 flex flex-wrap items-center gap-2">
            <Pill label={h.overall.label} tone={h.overall.tone} />
            <Pill label={h.source.label} tone={h.source.tone} />
            <Pill label={h.realtime.label} tone={h.realtime.tone} />
          </div>
        </div>
        <div className="flex gap-2">
          {h.metrics.map((m: { key: string; label: string; value: number; tone: string }) => (
            <div key={m.key} className={`min-w-[64px] rounded-xl border px-3 py-1.5 text-center ${m.tone === "warn" ? "border-amber-200 bg-amber-50" : "border-black/10"}`}>
              <div className={`text-lg font-black ${m.tone === "warn" ? "text-amber-600" : "text-ink"}`}>{m.value}</div>
              <div className="text-[10px] text-muted">{m.label}</div>
            </div>
          ))}
        </div>
      </div>

      {h.warnings.length > 0 && (
        <ul className="mt-3 space-y-1 border-t border-black/5 pt-3">
          {h.warnings.map((w: string, i: number) => (
            <li key={i} className="flex items-start gap-1.5 text-xs text-amber-700">
              <span className="mt-0.5">•</span>
              <span>{w}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
