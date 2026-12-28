"use client";

import { useState } from "react";

// 发布预检证据操作(客户端):复制脱敏证据文本 / 下载 .md / 下载 .json。
// 只接收服务端已脱敏的字符串,绝不接触 token;下载在浏览器内用 Blob 完成,不上传任何数据。
type ArchivePayload = {
  environment: string;
  operator: string;
  conclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  ready: boolean;
  blockers: string[];
  warnings: string[];
  evidenceText: string;
};

export default function RuntimeEvidenceActions({
  markdown,
  json,
  conclusion,
  generatedAt,
  archivePayload,
}: {
  markdown: string;
  json: string;
  conclusion: string;
  generatedAt: string;
  archivePayload: ArchivePayload;
}) {
  const [copied, setCopied] = useState(false);
  const [copyFailed, setCopyFailed] = useState(false);
  const [operator, setOperator] = useState(archivePayload.operator);
  const [archiving, setArchiving] = useState(false);
  const [archiveNote, setArchiveNote] = useState<{ tone: "ok" | "error"; text: string } | null>(null);

  async function archiveEvidence() {
    setArchiving(true);
    setArchiveNote(null);
    try {
      const res = await fetch("/api/admin/media/release-evidence", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          environment: archivePayload.environment,
          operator: operator.trim() || archivePayload.operator,
          conclusion: archivePayload.conclusion,
          ready: archivePayload.ready,
          blockers: archivePayload.blockers,
          warnings: archivePayload.warnings,
          evidenceText: archivePayload.evidenceText, // 已脱敏 markdown
        }),
      });
      const data = (await res.json().catch(() => ({}))) as { archive?: { id?: string }; error?: string };
      if (!res.ok || !data.archive) {
        setArchiveNote({ tone: "error", text: `未归档:${data.error ?? `请求失败(${res.status})`}` });
        return;
      }
      const shortId = String(data.archive.id ?? "").slice(0, 8);
      setArchiveNote({ tone: "ok", text: `已归档 #${shortId}(${archivePayload.conclusion})。仍需 reviewer 审批 accepted,归档不等于发布批准。` });
    } catch {
      setArchiveNote({ tone: "error", text: "未归档:无法连接后端,请稍后重试。" });
    } finally {
      setArchiving(false);
    }
  }

  function fallbackCopy(text: string): boolean {
    try {
      const ta = document.createElement("textarea");
      ta.value = text;
      ta.setAttribute("readonly", "");
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      const ok = document.execCommand("copy");
      document.body.removeChild(ta);
      return ok;
    } catch {
      return false;
    }
  }

  async function copyText() {
    let ok = false;
    try {
      await navigator.clipboard.writeText(markdown);
      ok = true;
    } catch {
      ok = fallbackCopy(markdown);
    }
    if (ok) {
      setCopied(true);
      setCopyFailed(false);
      window.setTimeout(() => setCopied(false), 1800);
    } else {
      setCopyFailed(true);
    }
  }

  function download(content: string, ext: "md" | "json") {
    try {
      const stamp = generatedAt.replace(/[:.]/g, "-");
      const blob = new Blob([content], { type: ext === "md" ? "text/markdown;charset=utf-8" : "application/json;charset=utf-8" });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `kwils-release-preflight-${conclusion}-${stamp}.${ext}`;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      URL.revokeObjectURL(url);
    } catch {
      /* 浏览器限制时忽略,用户仍可复制文本 */
    }
  }

  return (
    <div className="mt-4 rounded-xl border border-black/5 bg-white/70 p-3">
      <div className="flex flex-wrap items-center gap-2">
        <div className="text-xs font-semibold text-ink">发布预检证据(脱敏)</div>
        <div className="ml-auto flex flex-wrap gap-2">
          <button
            type="button"
            onClick={copyText}
            className="rounded-lg border border-ink/10 bg-ink px-2.5 py-1 text-[11px] font-semibold text-white hover:opacity-90"
          >
            {copied ? "已复制 ✓" : "复制证据文本"}
          </button>
          <button
            type="button"
            onClick={() => download(markdown, "md")}
            className="rounded-lg border border-black/10 bg-white px-2.5 py-1 text-[11px] font-semibold text-slate-600 hover:text-slate-800"
          >
            下载 .md
          </button>
          <button
            type="button"
            onClick={() => download(json, "json")}
            className="rounded-lg border border-black/10 bg-white px-2.5 py-1 text-[11px] font-semibold text-slate-600 hover:text-slate-800"
          >
            下载 .json
          </button>
        </div>
      </div>
      {copyFailed && (
        <div className="mt-2 rounded-lg border border-amber-100 bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
          浏览器未允许自动复制,请手动选择下方文本复制;内容已脱敏。
        </div>
      )}
      <textarea
        aria-label="发布预检证据文本(脱敏)"
        className="mt-2 h-40 w-full resize-none rounded-lg border border-black/10 bg-white p-2 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
        readOnly
        value={markdown}
      />
      <p className="mt-1 text-[11px] text-muted">
        这是脱敏发布预检证据,可发给开发/运维/审核沟通运行环境状态;不等于生产发布批准。
      </p>

      {/* 一键归档到已有发布证据归档/审批闭环(同源代理,token 不进浏览器) */}
      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex flex-wrap items-center gap-2">
          <label className="text-[11px] text-muted">归档操作人</label>
          <input
            value={operator}
            onChange={(e) => { setOperator(e.target.value); setArchiveNote(null); }}
            placeholder="Runtime Readiness"
            className="h-7 w-44 rounded-lg border border-black/10 bg-white px-2 text-[11px] outline-none focus:border-sport"
          />
          <button
            type="button"
            onClick={archiveEvidence}
            disabled={archiving}
            className="ml-auto rounded-lg border border-emerald-200 bg-emerald-50 px-2.5 py-1 text-[11px] font-semibold text-emerald-700 hover:bg-emerald-100 disabled:opacity-50"
          >
            {archiving ? "归档中…" : "归档预检证据"}
          </button>
        </div>
        {archiveNote && (
          <div
            className={`mt-2 rounded-lg border px-3 py-2 text-[11px] ${
              archiveNote.tone === "ok"
                ? "border-emerald-100 bg-emerald-50 text-emerald-800"
                : "border-amber-100 bg-amber-50 text-amber-800"
            }`}
          >
            {archiveNote.text}
          </div>
        )}
        <p className="mt-1 text-[11px] text-muted">
          归档会写入「媒体控制台 → 发布证据」后端记录,进入审批/accepted gate 闭环;归档成功也仍需 reviewer 审批,归档不等于发布批准。后端未配置时会明确报错,不会假成功。
        </p>
      </div>
    </div>
  );
}
