import Link from "next/link";
import { GOAL_PROGRESS_MILESTONES, GOAL_PROGRESS_NEXT_ACTIONS, GOAL_PROGRESS_RELEASE_GATE } from "@/lib/admin/goal-progress";

export default function GoalProgressCard() {
  return (
    <section className="mt-6 rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <div className="text-sm font-black text-ink">总目标进度</div>
          <p className="mt-1 text-xs text-muted">按已验证证据估算;未完成真机/生产/存储验证时不计入发布完成。</p>
        </div>
        <Link href="/admin/release-check" className="rounded-xl bg-ink px-3 py-2 text-xs font-semibold text-white hover:brightness-110">
          查看发布检查
        </Link>
      </div>

      <div className="mt-4 grid gap-3 md:grid-cols-3">
        {GOAL_PROGRESS_MILESTONES.map((item) => (
          <div key={item.label} className="rounded-xl border border-black/5 bg-slate-50/70 p-3">
            <div className="flex items-center justify-between gap-2">
              <span className="text-xs font-semibold text-ink">{item.label}</span>
              <span className="font-mono text-xs font-bold text-ink">{item.value}%</span>
            </div>
            <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-black/10">
              <div className={`h-full rounded-full ${item.tone}`} style={{ width: `${item.value}%` }} />
            </div>
          </div>
        ))}
      </div>

      <div className="mt-3 rounded-xl border border-red-100 bg-red-50/70 px-3 py-2 text-[11px] text-red-800">
        {GOAL_PROGRESS_RELEASE_GATE}
      </div>

      <div className="mt-3 grid gap-2 md:grid-cols-3">
        {GOAL_PROGRESS_NEXT_ACTIONS.slice(0, 3).map((action, index) => (
          <div key={action.label} className="rounded-xl border border-black/5 bg-white px-3 py-2 text-[11px] text-muted">
            <div className="flex items-center justify-between gap-2">
              <span className="font-mono font-bold text-sport">P{index}</span>
              <span className="font-mono text-[10px] uppercase tracking-wide text-muted">{action.owner}</span>
            </div>
            <div className="mt-1 font-semibold text-ink">{action.label}</div>
            <Link href={action.href} className="mt-2 inline-flex rounded-lg border border-black/10 px-2 py-1 font-semibold text-sport">
              {action.hrefLabel}
            </Link>
          </div>
        ))}
      </div>
    </section>
  );
}
