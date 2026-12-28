"use client";

import { useMemo, useState } from "react";

import { buildFieldQAArchivePayload } from "@/lib/media/field-qa-evidence-import.mjs";
import {
  FIELD_QA_REQUIRED_ITEMS,
  evaluateFieldQAConclusion,
  parseFieldQAEvidenceItems,
} from "@/lib/media/release-cockpit.mjs";

type Conclusion = "BLOCKED" | "READY_WITH_WARNINGS" | "READY";

const CONCLUSION_OPTIONS: { value: Conclusion; label: string }[] = [
  { value: "BLOCKED", label: "BLOCKED(仍有阻塞或人工项未完成)" },
  { value: "READY_WITH_WARNINGS", label: "READY_WITH_WARNINGS(可发布但有提醒)" },
  { value: "READY", label: "READY(自动化 + 7 项人工证据均已完成)" },
];

// 7 项清单的唯一权威定义在 lib/media/release-cockpit.mjs(与脚本 SUMMARY.json 的 id
// 一一对应,发布操作台 cockpit 也用同一份)。这里只做展示与粘贴内容的逐项核对。

// Field QA 证据导入:把 ios/KwilsApp/scripts/device-field-qa.sh 生成的 SUMMARY.md
// 整段粘贴进来,一键归档为 environment=device-field-qa,免得用户手动猜怎么把
// 真机脚本的输出弄进后台。归档只是"写进后端待审批",从不自动 accepted——
// accepted 仍然只能在下方「最近归档记录」里由审批人显式提交。
export default function FieldQAEvidenceImportPanel() {
  const [operator, setOperator] = useState("");
  const [conclusion, setConclusion] = useState<Conclusion>("BLOCKED");
  const [summaryText, setSummaryText] = useState("");
  const [archiving, setArchiving] = useState(false);
  const [note, setNote] = useState<{ tone: "ok" | "error"; text: string } | null>(null);

  // 粘贴即逐项核对:识别 SUMMARY.md / SUMMARY.json 里 7 项证据各自是否已放;
  // 有缺失时 READY 族结论会被闸门挡下(evaluateFieldQAConclusion,纯函数已单测)。
  const parsed = useMemo(() => (summaryText.trim() ? parseFieldQAEvidenceItems(summaryText) : null), [summaryText]);
  const verdict = useMemo(() => evaluateFieldQAConclusion({ parsed, conclusion }), [parsed, conclusion]);

  async function archive() {
    if (!verdict.allowed) {
      setNote({ tone: "error", text: verdict.reason });
      return;
    }
    const built = buildFieldQAArchivePayload({ operator, conclusion, summaryText });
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
        text: `已归档(#${json.archive?.id?.slice(0, 8) ?? "?"} · ${at})。仍需在下方「最近归档记录」里由审批人标记 accepted,才计入发布门禁。`,
      });
      setSummaryText("");
    } catch {
      setNote({ tone: "error", text: "无法连接后端,归档失败。" });
    } finally {
      setArchiving(false);
    }
  }

  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="text-xs text-muted">Field QA 证据导入(真机脚本)</div>
      <div className="mt-2 rounded-xl border border-sky-100 bg-sky-50 px-3 py-2 text-[11px] leading-relaxed text-sky-800">
        在 Mac 上跑 <code>npm run ios:field-qa</code>(见 docs/KWILS_FIELD_QA.md),按脚本输出的清单补齐 7 项人工截图/文本后,
        把生成的 <code>SUMMARY.md</code> 全文粘贴到下面,选择整体结论后点击归档——脚本自己不会替你判断人工项是否真的做完,
        结论需要你在这里确认。归档写入 environment=<code>device-field-qa</code>,不等于审批通过。
      </div>

      <details className="mt-2 rounded-xl border border-black/5 bg-slate-50/60 px-3 py-2">
        <summary className="cursor-pointer text-[11px] font-semibold text-slate-600">
          7 项人工证据具体指什么?(缺任何一项,结论都应选 BLOCKED)
        </summary>
        <ol className="mt-1.5 list-decimal space-y-0.5 pl-4">
          {FIELD_QA_REQUIRED_ITEMS.map((item) => (
            <li key={item.id} className="text-[11px] text-slate-600">
              {item.label} — {item.capture}(合格标准:{item.acceptance})
            </li>
          ))}
        </ol>
      </details>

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
          aria-label="Field QA 证据整体结论"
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
        aria-label="粘贴 device-field-qa.sh 的 SUMMARY.md 内容"
        className="mt-2 h-40 w-full resize-none rounded-xl border border-black/5 bg-slate-50 p-3 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
        placeholder="粘贴 runs/field-qa/<timestamp>/SUMMARY.md 全文(SUMMARY.json 亦可)……"
        value={summaryText}
        onChange={(e) => setSummaryText(e.target.value)}
      />

      {/* 粘贴内容逐项核对(实时):缺项时 READY 族结论会被挡下 */}
      {parsed && (
        <div className="mt-2 rounded-xl border border-black/5 bg-slate-50/60 px-3 py-2">
          <div className="text-[11px] font-semibold text-slate-600">
            粘贴内容核对:
            {parsed.recognized
              ? `已识别 ${parsed.presentIds.length}/7 项证据已放`
              : "未识别出 7 项证据清单(请粘贴 SUMMARY.md / SUMMARY.json 全文)"}
          </div>
          {parsed.recognized && (
            <ul className="mt-1 flex flex-wrap gap-1.5">
              {FIELD_QA_REQUIRED_ITEMS.map((item) => {
                const present = parsed.presentIds.includes(item.id);
                const missing = parsed.missingIds.includes(item.id);
                return (
                  <li
                    key={item.id}
                    className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${
                      present
                        ? "border-emerald-200 bg-emerald-50 text-emerald-700"
                        : missing
                          ? "border-red-200 bg-red-50 text-red-700"
                          : "border-slate-200 bg-white text-slate-500"
                    }`}
                  >
                    {item.label}:{present ? "已放" : missing ? "缺失" : "未识别"}
                  </li>
                );
              })}
            </ul>
          )}
        </div>
      )}

      {!verdict.allowed && (
        <div className="mt-2 rounded-lg border border-red-100 bg-red-50 px-3 py-2 text-[11px] text-red-800">
          {verdict.reason}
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
          disabled={archiving || !verdict.allowed}
          className="rounded-lg border border-emerald-200 bg-emerald-50 px-2.5 py-1 text-[11px] font-semibold text-emerald-700 hover:bg-emerald-100 disabled:opacity-50"
        >
          {archiving ? "归档中…" : "归档为 Field QA 证据"}
        </button>
      </div>
    </div>
  );
}
