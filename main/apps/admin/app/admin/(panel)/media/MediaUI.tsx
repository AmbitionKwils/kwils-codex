import type { ReactNode } from "react";

// 旧助手入口已移除;保留空组件以兼容各媒体页签名,避免大面积改动。
export function AgentChip(_props: { name: string }) {
  return null;
}

export function Panel({ title, action, children }: { title?: string; action?: ReactNode; children: ReactNode }) {
  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      {(title || action) && (
        <div className="mb-4 flex items-center justify-between">
          {title && <h2 className="text-sm font-bold text-ink">{title}</h2>}
          {action}
        </div>
      )}
      {children}
    </div>
  );
}

export function DataTable({ head, rows, empty }: { head: string[]; rows: ReactNode[][]; empty?: string }) {
  if (rows.length === 0) {
    return <div className="rounded-xl border border-dashed border-black/10 p-10 text-center text-sm text-muted">{empty ?? "暂无数据"}</div>;
  }
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-sm">
        <thead>
          <tr className="border-b border-black/5 text-left text-xs text-muted">
            {head.map((h) => <th key={h} className="px-3 py-2 font-semibold">{h}</th>)}
          </tr>
        </thead>
        <tbody>
          {rows.map((r, i) => (
            <tr key={i} className="border-b border-black/5 last:border-0 hover:bg-fog/50">
              {r.map((c, j) => <td key={j} className="px-3 py-3 align-middle">{c}</td>)}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

const TONES: Record<string, string> = {
  green: "bg-sport/10 text-sport",
  blue: "bg-blue-500/10 text-blue-600",
  amber: "bg-amber-500/10 text-amber-600",
  red: "bg-red-500/10 text-red-600",
  gray: "bg-black/5 text-muted",
  purple: "bg-pulse/10 text-pulse",
};

export function Badge({ label, tone = "gray" }: { label: string; tone?: keyof typeof TONES }) {
  return <span className={`inline-block rounded-full px-2 py-0.5 text-[11px] font-bold ${TONES[tone] ?? TONES.gray}`}>{label}</span>;
}

export function LiveBadge({ live }: { live: boolean }) {
  return live ? (
    <span className="inline-flex items-center gap-1 rounded-full bg-sport/10 px-2.5 py-1 text-[11px] font-bold text-sport">● 实时数据</span>
  ) : (
    <span className="inline-flex items-center gap-1 rounded-full bg-black/5 px-2.5 py-1 text-[11px] font-bold text-muted">○ 演示数据(未连后端)</span>
  );
}

export function StatCard({ label, value, sub, tone = "text-ink" }: { label: string; value: string; sub?: string; tone?: string }) {
  return (
    <div className="rounded-2xl border border-black/5 bg-white p-4 shadow-sm">
      <div className="text-xs text-muted">{label}</div>
      <div className={`mt-1 text-2xl font-black ${tone}`}>{value}</div>
      {sub && <div className="mt-0.5 text-[11px] text-muted">{sub}</div>}
    </div>
  );
}

export function Progress({ value }: { value: number }) {
  return (
    <div className="h-1.5 w-28 overflow-hidden rounded-full bg-black/5">
      <div className="h-full rounded-full bg-sport" style={{ width: `${Math.round(Math.min(1, Math.max(0, value)) * 100)}%` }} />
    </div>
  );
}

export function aiStateTone(state: string): keyof typeof TONES {
  if (state === "completed") return "green";
  if (state === "failed") return "red";
  if (state === "cancelled") return "gray";
  if (state === "waiting_retry" || state === "waiting_model") return "amber";
  return "blue";
}

export const AI_STATE_LABEL: Record<string, string> = {
  queued: "排队中", uploading_inputs: "上传输入", processing: "处理中",
  waiting_model: "等待模型", waiting_retry: "等待重试", completed: "已完成",
  failed: "失败", cancelled: "已取消",
};

export const UPLOAD_STATE_LABEL: Record<string, string> = {
  pending: "待上传", hashing: "校验中", uploading: "上传中", paused: "已暂停",
  completed: "已完成", failed: "失败", cancelled: "已取消",
};
