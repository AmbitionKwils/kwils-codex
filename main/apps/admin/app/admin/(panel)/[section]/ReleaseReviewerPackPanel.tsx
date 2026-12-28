"use client";

import { useState } from "react";

// Release Reviewer Pack 客户端面板:只负责展示/复制/下载服务端构建好的脱敏交接包。
// props 全是已脱敏字符串(Markdown / JSON 文本 / 标签),不含任何 env 值或凭据;
// 下载走浏览器 Blob,不新增后端端点。它是操作工具,不改变发布审批逻辑。

const CONCLUSION_UI: Record<string, { label: string; cls: string }> = {
  NOT_READY: { label: "NOT READY", cls: "border-red-200 bg-red-50 text-red-700" },
  READY_WITH_WARNINGS: { label: "READY_WITH_WARNINGS", cls: "border-amber-200 bg-amber-50 text-amber-700" },
  READY: { label: "READY", cls: "border-emerald-200 bg-emerald-50 text-emerald-700" },
};

export default function ReleaseReviewerPackPanel({
  conclusion,
  generatedAt,
  markdown,
  jsonText,
  blockerCount,
  nextActions,
}: {
  conclusion: string;
  generatedAt: string;
  markdown: string;
  jsonText: string;
  blockerCount: number;
  nextActions: string[];
}) {
  const [copied, setCopied] = useState(false);
  const [copyFailed, setCopyFailed] = useState(false);
  const ui = CONCLUSION_UI[conclusion] ?? CONCLUSION_UI.NOT_READY;
  const stamp = generatedAt.replace(/[:.]/g, "-");

  async function copyMarkdown() {
    try {
      await navigator.clipboard.writeText(markdown);
      setCopied(true);
      setCopyFailed(false);
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      setCopyFailed(true);
    }
  }

  function download(name: string, content: string, type: string) {
    const url = URL.createObjectURL(new Blob([content], { type }));
    const a = document.createElement("a");
    a.href = url;
    a.download = name;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  }

  return (
    <div className="mb-6 rounded-2xl border border-black/5 bg-white p-4 shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="text-sm font-black text-ink">Release Reviewer Pack</div>
        <span className={`rounded-full border px-2.5 py-1 text-xs font-bold ${ui.cls}`}>{ui.label}</span>
      </div>
      <p className="mt-1 text-[11px] text-muted">
        脱敏证据交接包(Markdown + JSON):给审阅人/发布负责人看的当前发布状态快照。它不是发布批准;
        发布判定权威仍是 accepted evidence gate + RC 检查行。
      </p>

      <div className="mt-2 flex flex-wrap items-center gap-3 text-[11px] text-slate-600">
        <span>阻塞 {blockerCount} 项</span>
        <span className="text-slate-400">·</span>
        <span>生成于 {new Date(generatedAt).toLocaleString()}</span>
      </div>

      {nextActions.length > 0 && (
        <ol className="mt-2 list-decimal space-y-0.5 pl-4">
          {nextActions.slice(0, 3).map((a, i) => (
            <li key={i} className="text-[11px] text-slate-600">{a}</li>
          ))}
        </ol>
      )}

      <div className="mt-3 flex flex-wrap gap-2">
        <button
          type="button"
          onClick={copyMarkdown}
          className="rounded-lg border border-ink/10 bg-ink px-2.5 py-1 text-[11px] font-semibold text-white hover:opacity-90"
        >
          {copied ? "已复制 ✓" : "复制 Markdown"}
        </button>
        <button
          type="button"
          onClick={() => download(`kwils-release-reviewer-pack-${stamp}.md`, markdown, "text/markdown")}
          className="rounded-lg border border-black/5 bg-white px-2.5 py-1 text-[11px] font-semibold text-slate-600 hover:text-slate-800"
        >
          下载 Markdown
        </button>
        <button
          type="button"
          onClick={() => download(`kwils-release-reviewer-pack-${stamp}.json`, jsonText, "application/json")}
          className="rounded-lg border border-black/5 bg-white px-2.5 py-1 text-[11px] font-semibold text-slate-600 hover:text-slate-800"
        >
          下载 JSON
        </button>
      </div>
      {copyFailed && (
        <div className="mt-2 rounded-lg border border-amber-100 bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
          浏览器未允许自动复制,请用「下载 Markdown」获取同样内容。
        </div>
      )}
    </div>
  );
}
