import {
  GOAL_PROGRESS_DOC,
  GOAL_PROGRESS_MILESTONES,
  GOAL_PROGRESS_NEXT_ACTIONS,
  GOAL_PROGRESS_PILLARS,
  GOAL_PROGRESS_RELEASE_GATE,
} from "@/lib/admin/goal-progress";
import ActionCommandCopy from "./ActionCommandCopy";

export default function GoalProgressPanel() {
  return (
    <div className="mb-6 rounded-2xl border border-black/5 bg-white p-4 shadow-sm">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div className="text-sm font-black text-ink">总目标进度(Kwils Goal Progress)</div>
          <p className="mt-1 text-[11px] text-muted">
            这是发布负责人估算,只按已验证证据计入;真机、生产、存储、付费服务未验证时不算完成。
          </p>
        </div>
        <span className="font-mono text-[11px] text-muted">
          {GOAL_PROGRESS_DOC}
        </span>
      </div>

      <div className="mt-3 grid gap-2 md:grid-cols-3">
        {GOAL_PROGRESS_MILESTONES.map((m) => (
          <div key={m.label} className="rounded-xl border border-black/5 bg-slate-50/60 p-3">
            <div className="flex items-center justify-between gap-2">
              <span className="text-xs font-semibold text-ink">{m.label}</span>
              <span className="font-mono text-xs font-bold text-ink">{m.value}%</span>
            </div>
            <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-black/10">
              <div className={`h-full rounded-full ${m.tone}`} style={{ width: `${m.value}%` }} />
            </div>
            <p className="mt-2 text-[11px] leading-relaxed text-muted">{m.note}</p>
          </div>
        ))}
      </div>

      <div className="mt-3 grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
        {GOAL_PROGRESS_PILLARS.map(({ label, value, blocker }) => (
          <div key={label} className="rounded-xl border border-black/5 bg-white px-3 py-2">
            <div className="flex items-center justify-between gap-2">
              <span className="text-[11px] font-semibold text-ink">{label}</span>
              <span className="font-mono text-[11px] text-muted">{value}%</span>
            </div>
            <div className="mt-1.5 h-1 overflow-hidden rounded-full bg-black/10">
              <div className="h-full rounded-full bg-sport" style={{ width: `${value}%` }} />
            </div>
            <p className="mt-1.5 text-[10px] text-muted">主阻塞:{blocker}</p>
          </div>
        ))}
      </div>

      <div className="mt-3 rounded-xl border border-red-100 bg-red-50/70 px-3 py-2 text-[11px] text-red-800">
        {GOAL_PROGRESS_RELEASE_GATE}
      </div>

      <div className="mt-3 rounded-xl border border-black/5 bg-slate-50/80 p-3">
        <div className="text-[11px] font-bold text-ink">下一步最高优先级</div>
        <div className="mt-2 grid gap-2 md:grid-cols-2">
          {GOAL_PROGRESS_NEXT_ACTIONS.map((action, index) => (
            <div key={action.label} className="rounded-lg bg-white px-3 py-2 text-[11px] text-muted">
              <div className="flex items-start gap-2">
                <span className="font-mono font-bold text-sport">{String(index + 1).padStart(2, "0")}</span>
                <div className="min-w-0 flex-1">
                  <div className="font-semibold text-ink">{action.label}</div>
                  <div className="mt-1 flex flex-wrap gap-1.5">
                    <span className="rounded-full bg-sport/10 px-2 py-0.5 font-semibold text-sport">{action.owner}</span>
                    <span className="rounded-full bg-black/5 px-2 py-0.5">证据:{action.evidence}</span>
                  </div>
                  <div className="mt-2 rounded-md bg-slate-50 px-2 py-1 font-mono text-[10px] text-ink">{action.command}</div>
                  <div className="mt-2 flex flex-wrap gap-2">
                    <a href={action.href} className="inline-flex rounded-lg border border-black/10 px-2 py-1 font-semibold text-sport">
                      {action.hrefLabel}
                    </a>
                    <ActionCommandCopy command={action.command} />
                  </div>
                </div>
              </div>
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}
