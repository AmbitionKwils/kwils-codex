"use client";

import { useMemo, useState } from "react";

import {
  PRODUCTION_SMOKE_ENVIRONMENT,
  buildProductionSmokeArchivePayload,
  parseProductionSmokeEvidence,
} from "@/lib/media/production-smoke-evidence-import.mjs";

type Conclusion = "BLOCKED" | "READY_WITH_WARNINGS" | "READY";

const CONCLUSION_OPTIONS: { value: Conclusion; label: string }[] = [
  { value: "BLOCKED", label: "BLOCKED(未跑、失败或仍有阻塞)" },
  { value: "READY_WITH_WARNINGS", label: "READY_WITH_WARNINGS(生产 smoke 通过但有提醒)" },
  { value: "READY", label: "READY(生产 smoke 已通过)" },
];

export default function ProductionSmokeEvidenceImportPanel() {
  const [operator, setOperator] = useState("");
  const [conclusion, setConclusion] = useState<Conclusion>("BLOCKED");
  const [summaryText, setSummaryText] = useState("");
  const [archiving, setArchiving] = useState(false);
  const [note, setNote] = useState<{ tone: "ok" | "error"; text: string } | null>(null);

  const parsed = useMemo(() => (summaryText.trim() ? parseProductionSmokeEvidence(summaryText) : null), [summaryText]);
  const preview = useMemo(
    () => buildProductionSmokeArchivePayload({ operator, conclusion, summaryText }),
    [operator, conclusion, summaryText],
  );

  async function archive() {
    const built = buildProductionSmokeArchivePayload({ operator, conclusion, summaryText });
    if (!built.ok) {
      setNote({ tone: "error", text: built.error });
      return;
    }
    setArchiving(true);
    setNote(null);
    try {
      const res = await fetch("/api/admin/media/release-evidence", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(built.payload),
      });
      const json = (await res.json().catch(() => ({}))) as {
        archive?: { id?: string; archived_at?: string };
        error?: string;
      };
      if (!res.ok) {
        setNote({ tone: "error", text: json.error ?? `归档失败(${res.status})` });
        return;
      }
      const at = json.archive?.archived_at ? new Date(json.archive.archived_at).toLocaleString() : "";
      setNote({
        tone: "ok",
        text: `已归档(#${json.archive?.id?.slice(0, 8) ?? "?"} · ${at})。仍需在下方「最近归档记录」里由审批人标记 accepted,才计入生产 smoke 证据状态。`,
      });
      setSummaryText("");
    } catch {
      setNote({ tone: "error", text: "无法连接后端,归档失败。" });
    } finally {
      setArchiving(false);
    }
  }

  const blockers = preview.ok ? preview.payload.blockers : [];

  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="text-xs text-muted">Production Smoke 证据导入</div>
      <div className="mt-2 rounded-xl border border-indigo-100 bg-indigo-50 px-3 py-2 text-[11px] leading-relaxed text-indigo-800">
        在 <code>apps/admin</code> 运行 <code>npm run browser-smoke:production-env</code> 后,把生成的{" "}
        <code>runs/admin-browser-smoke/&lt;timestamp&gt;/SUMMARY.md</code> 或 <code>SUMMARY.json</code> 粘贴到这里。
        归档写入 environment=<code>production-browser-smoke</code>。它只证明生产后台浏览器 smoke,不替代 7 项 Field QA,
        也不会自动 accepted。
      </div>

      <div className="mt-3 flex flex-wrap items-center gap-2">
        <label className="text-[11px] text-muted">操作人</label>
        <input
          className="h-7 min-w-[140px] flex-1 rounded-lg border border-black/5 bg-slate-50 px-2 text-xs text-ink outline-none"
          placeholder="填写发布值班人(勿写 token)"
          value={operator}
          onChange={(e) => setOperator(e.target.value)}
        />
      </div>

      <div className="mt-2 flex flex-wrap items-center gap-2">
        <label className="text-[11px] text-muted">整体结论(需你确认)</label>
        <select
          aria-label="Production Smoke 证据整体结论"
          className="h-7 rounded-lg border border-black/5 bg-slate-50 px-2 text-[11px] text-ink outline-none"
          value={conclusion}
          onChange={(e) => setConclusion(e.target.value as Conclusion)}
        >
          {CONCLUSION_OPTIONS.map((opt) => (
            <option key={opt.value} value={opt.value}>
              {opt.label}
            </option>
          ))}
        </select>
      </div>

      <textarea
        aria-label="粘贴 Production Browser Smoke 的 SUMMARY.md 或 SUMMARY.json 内容"
        className="mt-2 h-36 w-full resize-none rounded-xl border border-black/5 bg-slate-50 p-3 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
        placeholder="粘贴 runs/admin-browser-smoke/<timestamp>/SUMMARY.md 或 SUMMARY.json 全文……"
        value={summaryText}
        onChange={(e) => setSummaryText(e.target.value)}
      />

      {parsed && (
        <div className="mt-2 rounded-xl border border-black/5 bg-slate-50/60 px-3 py-2 text-[11px] text-slate-600">
          {parsed.recognized ? (
            <div className="flex flex-wrap gap-2">
              <span>mode={parsed.mode}</span>
              <span>status={parsed.status}</span>
              <span>pages={parsed.pageCount}</span>
              <span>pass={parsed.passCount}</span>
              <span>blocked/fail={parsed.blockedOrFailCount}</span>
            </div>
          ) : (
            "未识别出 Production Browser Smoke SUMMARY。"
          )}
        </div>
      )}

      {blockers.length > 0 && (
        <div className="mt-2 rounded-lg border border-amber-100 bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
          <div className="font-semibold">此归档会被强制按 BLOCKED 留痕:</div>
          <ul className="mt-1 list-disc pl-4">
            {blockers.map((item) => (
              <li key={item}>{item}</li>
            ))}
          </ul>
        </div>
      )}

      {note && (
        <div
          className={`mt-2 rounded-lg border px-3 py-2 text-[11px] ${
            note.tone === "ok" ? "border-emerald-100 bg-emerald-50 text-emerald-800" : "border-amber-100 bg-amber-50 text-amber-800"
          }`}
        >
          {note.text}
        </div>
      )}

      <div className="mt-3">
        <button
          type="button"
          onClick={archive}
          disabled={archiving}
          className="rounded-lg border border-indigo-200 bg-indigo-50 px-2.5 py-1 text-[11px] font-semibold text-indigo-700 hover:bg-indigo-100 disabled:opacity-50"
        >
          {archiving ? "归档中…" : "归档为 Production Smoke 证据"}
        </button>
      </div>
    </div>
  );
}
