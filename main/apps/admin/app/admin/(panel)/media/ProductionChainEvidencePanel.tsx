"use client";

import { useMemo, useState } from "react";

import {
  PRODUCTION_CHAIN_REQUIRED_ITEMS,
  buildProductionChainArchivePayload,
  evaluateProductionChainEvidence,
  parseProductionChainEvidenceText,
} from "@/lib/media/production-chain-evidence.mjs";

type Conclusion = "BLOCKED" | "READY_WITH_WARNINGS" | "READY";

const CREATE_RUN_COMMAND = 'npm run production-chain:qa -- --operator "<operator-name>"';
const RESUME_RUN_COMMAND = 'npm run production-chain:qa -- --resume runs/production-chain/<timestamp> --operator "<operator-name>"';

const CONCLUSION_OPTIONS: { value: Conclusion; label: string }[] = [
  { value: "BLOCKED", label: "BLOCKED(缺证据、失败或只做部分留痕)" },
  { value: "READY_WITH_WARNINGS", label: "READY_WITH_WARNINGS(8 项齐全但有风险)" },
  { value: "READY", label: "READY(8 项生产链路证据齐全)" },
];

export default function ProductionChainEvidencePanel() {
  const [operator, setOperator] = useState("");
  const [conclusion, setConclusion] = useState<Conclusion>("BLOCKED");
  const [evidenceText, setEvidenceText] = useState("");
  const [archiving, setArchiving] = useState(false);
  const [copiedCommand, setCopiedCommand] = useState<string | null>(null);
  const [note, setNote] = useState<{ tone: "ok" | "error"; text: string } | null>(null);

  const parsed = useMemo(() => parseProductionChainEvidenceText(evidenceText), [evidenceText]);
  const evaluation = useMemo(
    () => evaluateProductionChainEvidence({ text: evidenceText, conclusion }),
    [evidenceText, conclusion],
  );
  const readyDisabled = parsed.missingItems.length > 0 || !parsed.recognized;

  async function copyCommand(id: string, command: string) {
    await navigator.clipboard.writeText(command);
    setCopiedCommand(id);
    window.setTimeout(() => setCopiedCommand((current) => (current === id ? null : current)), 1400);
  }

  async function archive() {
    const built = buildProductionChainArchivePayload({ operator, conclusion, evidenceText });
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
      const json = (await res.json().catch(() => ({}))) as { archive?: { id?: string; archived_at?: string }; error?: string };
      if (!res.ok) {
        setNote({ tone: "error", text: json.error ?? `归档失败(${res.status})` });
        return;
      }
      const at = json.archive?.archived_at ? new Date(json.archive.archived_at).toLocaleString() : "";
      setNote({
        tone: "ok",
        text: `已归档 Production Chain Evidence (#${json.archive?.id?.slice(0, 8) ?? "?"} · ${at})。仍需在「最近归档记录」中审批 accepted 后才计入发布证据。`,
      });
      setEvidenceText("");
      setConclusion("BLOCKED");
    } catch {
      setNote({ tone: "error", text: "无法连接后端,归档失败。" });
    } finally {
      setArchiving(false);
    }
  }

  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="text-xs text-muted">Production Chain Evidence</div>
      <div className="mt-2 rounded-xl border border-sky-100 bg-sky-50 px-3 py-2 text-[11px] leading-relaxed text-sky-800">
        用于证明真实生产链路:真机登录 → <code>/live/ingest</code> → RTMP/SRS → 播放/转推 → DVR/存储 →
        后台可见 → SSE 新鲜度。8 项缺一项时不能选择 READY,只能按 BLOCKED 诚实留痕。不要粘贴 stream key、signed URL、token 或密码。
      </div>

      <div className="mt-3 rounded-xl border border-slate-200 bg-slate-950 p-3 text-white">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <div className="text-[11px] font-semibold uppercase tracking-[0.18em] text-cyan-200">Runner command</div>
            <div className="mt-1 text-[11px] leading-relaxed text-slate-300">
              先在本机生成 evidence folder,补齐文件后把 <code>SUMMARY.md</code> 或 <code>SUMMARY.json</code> 粘贴到下方。若任何项仍是 MANUAL 或 BLOCKED,只能按 BLOCKED 归档。
            </div>
          </div>
          <div className="rounded-full border border-amber-300/40 bg-amber-300/10 px-2 py-1 text-[10px] font-semibold text-amber-100">
            incomplete summary = BLOCKED
          </div>
        </div>

        <div className="mt-3 grid gap-2 lg:grid-cols-2">
          {[
            { id: "create", label: "创建 evidence run", command: CREATE_RUN_COMMAND },
            { id: "resume", label: "补齐后 resume", command: RESUME_RUN_COMMAND },
          ].map((item) => (
            <div key={item.id} className="rounded-lg border border-white/10 bg-white/[0.04] p-2">
              <div className="mb-1 flex items-center justify-between gap-2">
                <span className="text-[11px] font-semibold text-slate-200">{item.label}</span>
                <button
                  type="button"
                  onClick={() => copyCommand(item.id, item.command)}
                  className="rounded-md border border-cyan-300/30 bg-cyan-300/10 px-2 py-0.5 text-[10px] font-semibold text-cyan-100 hover:bg-cyan-300/20"
                >
                  {copiedCommand === item.id ? "已复制" : "复制命令"}
                </button>
              </div>
              <code className="block overflow-x-auto whitespace-nowrap rounded-md bg-black/30 px-2 py-1.5 text-[10px] text-cyan-100">
                {item.command}
              </code>
            </div>
          ))}
        </div>

        <div className="mt-3">
          <div className="text-[10px] font-semibold uppercase tracking-[0.16em] text-slate-400">Required evidence files</div>
          <div className="mt-2 grid gap-1.5 sm:grid-cols-2">
            {PRODUCTION_CHAIN_REQUIRED_ITEMS.map((item) => (
              <div key={item.id} className="rounded-md border border-white/10 bg-white/[0.035] px-2 py-1.5">
                <div className="font-mono text-[10px] text-cyan-100">{item.file}</div>
                <div className="mt-0.5 text-[10px] text-slate-400">{item.label}</div>
              </div>
            ))}
          </div>
        </div>
      </div>

      <div className="mt-3 grid gap-2 md:grid-cols-2">
        {PRODUCTION_CHAIN_REQUIRED_ITEMS.map((item) => {
          const present = parsed.presentItems.some((p) => p.id === item.id);
          return (
            <div key={item.id} className="rounded-xl border border-black/5 bg-slate-50/60 p-2.5">
              <div className="flex flex-wrap items-center gap-2">
                <span className="font-mono text-[10px] text-slate-400">{item.id}</span>
                <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${present ? "border-emerald-200 bg-emerald-50 text-emerald-700" : "border-red-200 bg-red-50 text-red-700"}`}>
                  {present ? "recognized" : "missing"}
                </span>
              </div>
              <div className="mt-1 text-[11px] font-semibold text-ink">{item.label}</div>
              <div className="mt-0.5 text-[11px] text-slate-600">拍什么:{item.capture}</div>
              <div className="mt-0.5 text-[11px] text-slate-500">合格:{item.acceptance}</div>
            </div>
          );
        })}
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
        <label className="text-[11px] text-muted">整体结论</label>
        <select
          aria-label="Production Chain Evidence 结论"
          className="h-7 rounded-lg border border-black/5 bg-slate-50 px-2 text-[11px] text-ink outline-none"
          value={conclusion}
          onChange={(e) => setConclusion(e.target.value as Conclusion)}
        >
          {CONCLUSION_OPTIONS.map((opt) => (
            <option key={opt.value} value={opt.value} disabled={opt.value !== "BLOCKED" && readyDisabled}>
              {opt.label}
            </option>
          ))}
        </select>
        <span className="text-[11px] text-muted">
          已识别 {parsed.presentItems.length}/8
        </span>
      </div>

      <textarea
        aria-label="粘贴 Production Chain Evidence 证据"
        className="mt-2 h-44 w-full resize-none rounded-xl border border-black/5 bg-slate-50 p-3 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
        placeholder={PRODUCTION_CHAIN_REQUIRED_ITEMS.map((i) => `${i.id}: <粘贴 ${i.label} 的脱敏证据摘要>`).join("\n")}
        value={evidenceText}
        onChange={(e) => setEvidenceText(e.target.value)}
      />

      {parsed.missingItems.length > 0 && (
        <div className="mt-2 rounded-lg border border-amber-100 bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
          缺少 {parsed.missingItems.length} 项:{parsed.missingItems.map((i) => i.label).join("、")}。READY / READY_WITH_WARNINGS 已禁用。
        </div>
      )}

      {evaluation.blockers.length > 0 && conclusion === "BLOCKED" && (
        <div className="mt-2 rounded-lg border border-slate-100 bg-slate-50 px-3 py-2 text-[11px] text-slate-600">
          BLOCKED 留痕会记录当前缺项,不会假装生产链路已通过。
        </div>
      )}

      {note && (
        <div className={`mt-2 rounded-lg border px-3 py-2 text-[11px] ${note.tone === "ok" ? "border-emerald-100 bg-emerald-50 text-emerald-800" : "border-amber-100 bg-amber-50 text-amber-800"}`}>
          {note.text}
        </div>
      )}

      <div className="mt-3">
        <button
          type="button"
          onClick={archive}
          disabled={archiving}
          className="rounded-lg border border-sky-200 bg-sky-50 px-2.5 py-1 text-[11px] font-semibold text-sky-700 hover:bg-sky-100 disabled:opacity-50"
        >
          {archiving ? "归档中…" : "归档为 Production Chain Evidence"}
        </button>
      </div>
    </div>
  );
}
