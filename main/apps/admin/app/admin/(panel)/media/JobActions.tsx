"use client";

import { AlertTriangle, CheckCircle2, Loader2, RotateCcw, StopCircle } from "lucide-react";
import { useState } from "react";
import { useRouter } from "next/navigation";
import {
  actionLabel,
  actionPendingLabel,
  actionSuccessMessage,
  cancelConfirmationCopy,
  isActionDisabled,
  userFacingError,
  type JobAction,
} from "@/lib/media/job-action-ux.mjs";

// AI 任务运维按钮:真实调用 PATCH /api/admin/media/ai-jobs/:id,成功后刷新数据;失败显示真实原因(不假装成功)。
export default function JobActions({ id, canRetry, canCancel }: { id: string; canRetry: boolean; canCancel: boolean }) {
  const router = useRouter();
  const [busy, setBusy] = useState<null | JobAction>(null);
  const [notice, setNotice] = useState<{ tone: "success" | "error"; text: string } | null>(null);
  const [confirmCancel, setConfirmCancel] = useState(false);
  const disabled = isActionDisabled(busy);

  async function run(action: JobAction) {
    setBusy(action);
    setNotice(null);
    setConfirmCancel(false);
    try {
      const res = await fetch(`/api/admin/media/ai-jobs/${id}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action }),
      });
      const json = await res.json().catch(() => ({}));
      if (!res.ok) {
        setNotice({ tone: "error", text: userFacingError(json?.code ?? json?.error, res.status) });
      } else {
        setNotice({ tone: "success", text: actionSuccessMessage(action) });
        window.setTimeout(() => router.refresh(), 450);
      }
    } catch {
      setNotice({ tone: "error", text: userFacingError(undefined, 0) });
    } finally {
      setBusy(null);
    }
  }

  if (!canRetry && !canCancel) {
    return <span className="text-[11px] text-muted">无需操作</span>;
  }

  const confirm = cancelConfirmationCopy(id);

  return (
    <div className="flex min-w-[190px] flex-col gap-2">
      <div className="flex items-center gap-2">
        {canRetry && (
          <button
            disabled={disabled}
            onClick={() => run("retry")}
            title={actionLabel("retry")}
            className="inline-flex h-8 items-center gap-1.5 rounded-lg bg-sport px-2.5 text-xs font-semibold text-white shadow-sm shadow-blue-500/10 transition hover:bg-sport-dark disabled:cursor-not-allowed disabled:opacity-50"
          >
            {busy === "retry" ? <Loader2 size={14} className="animate-spin" /> : <RotateCcw size={14} />}
            {busy === "retry" ? actionPendingLabel("retry") : actionLabel("retry")}
          </button>
        )}
        {canCancel && (
          <button
            disabled={disabled}
            onClick={() => setConfirmCancel(true)}
            title={actionLabel("cancel")}
            className="inline-flex h-8 items-center gap-1.5 rounded-lg border border-red-200 bg-red-50 px-2.5 text-xs font-semibold text-red-700 transition hover:border-red-300 hover:bg-red-100 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {busy === "cancel" ? <Loader2 size={14} className="animate-spin" /> : <StopCircle size={14} />}
            {busy === "cancel" ? actionPendingLabel("cancel") : actionLabel("cancel")}
          </button>
        )}
      </div>

      {confirmCancel && canCancel && (
        <div className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-[11px] text-amber-950 shadow-sm">
          <div className="flex items-center gap-1.5 font-semibold">
            <AlertTriangle size={14} className="text-amber-600" />
            {confirm.title}
          </div>
          <p className="mt-1 leading-relaxed text-amber-800">{confirm.body}</p>
          <div className="mt-2 flex items-center gap-2">
            <button
              disabled={disabled}
              onClick={() => run("cancel")}
              className="rounded-md bg-amber-600 px-2 py-1 font-semibold text-white disabled:cursor-not-allowed disabled:opacity-50"
            >
              {confirm.confirmLabel}
            </button>
            <button
              disabled={disabled}
              onClick={() => setConfirmCancel(false)}
              className="rounded-md border border-amber-200 bg-white px-2 py-1 font-semibold text-amber-800 disabled:cursor-not-allowed disabled:opacity-50"
            >
              {confirm.cancelLabel}
            </button>
          </div>
        </div>
      )}

      {notice && (
        <div
          aria-live="polite"
          className={`inline-flex items-center gap-1.5 rounded-lg px-2 py-1 text-[11px] font-medium ${
            notice.tone === "success" ? "bg-emerald-50 text-emerald-700" : "bg-red-50 text-red-700"
          }`}
        >
          {notice.tone === "success" ? <CheckCircle2 size={13} /> : <AlertTriangle size={13} />}
          {notice.text}
        </div>
      )}
    </div>
  );
}
