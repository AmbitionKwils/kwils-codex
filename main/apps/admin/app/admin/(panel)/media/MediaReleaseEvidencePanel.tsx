"use client";

import { useEffect, useMemo, useState } from "react";

import {
  buildReleaseEvidence,
  REQUIRED_RELEASE_EVIDENCE_CHECKS,
  type ReleaseEvidencePreflight,
  type ReleaseEvidenceStatus,
} from "@/lib/media/media-release-evidence.mjs";

type ManualDraft = Record<string, { status: ReleaseEvidenceStatus; evidence: string; owner: string }>;

type ReviewDecision = "pending" | "accepted" | "rejected" | "needs_changes";

// 归档列表行(后端 snake_case 透传);summary_json 含已脱敏的 blockers/warnings 摘要。
type ArchiveRow = {
  id: string;
  archived_at: string;
  operator: string;
  environment: string;
  conclusion: string;
  ready: number;
  blocker_count: number;
  warning_count: number;
  reviewer: string;
  review_decision: ReviewDecision;
  review_note: string;
  reviewed_at: string;
};

type ArchiveDetail = ArchiveRow & {
  evidence_text: string;
  summary_json: string;
};

type ArchiveDetailState =
  | { status: "loading" }
  | { status: "error"; message: string }
  | { status: "ready"; row: ArchiveDetail };

// 审批历史行(审计时间线)。
type ReviewRow = {
  id: string;
  reviewer: string;
  decision: ReviewDecision;
  note: string;
  created_at: string;
};

type ReviewsState =
  | { status: "loading" }
  | { status: "error"; message: string }
  | { status: "ready"; rows: ReviewRow[] };

const STORAGE_KEY = "kwils:media-release-evidence:draft:v1";

const STATUS_OPTIONS: { value: ReleaseEvidenceStatus; label: string; cls: string }[] = [
  { value: "pending", label: "待办", cls: "border-slate-200 bg-slate-50 text-slate-600" },
  { value: "pass", label: "PASS", cls: "border-emerald-200 bg-emerald-50 text-emerald-700" },
  { value: "warn", label: "WARN", cls: "border-amber-200 bg-amber-50 text-amber-700" },
  { value: "fail", label: "FAIL", cls: "border-red-200 bg-red-50 text-red-700" },
];

const CONCLUSION_CLS: Record<string, string> = {
  READY: "border-emerald-200 bg-emerald-50 text-emerald-700",
  READY_WITH_WARNINGS: "border-amber-200 bg-amber-50 text-amber-700",
  BLOCKED: "border-red-200 bg-red-50 text-red-700",
};

const CONCLUSION_LABEL: Record<string, string> = {
  READY: "可发布",
  READY_WITH_WARNINGS: "可发布 · 有提醒",
  BLOCKED: "未就绪 · 有阻塞",
};

const REVIEW_LABEL: Record<ReviewDecision, string> = {
  pending: "待审批",
  accepted: "已接受",
  rejected: "已退回",
  needs_changes: "需修改",
};

const REVIEW_CLS: Record<ReviewDecision, string> = {
  pending: "border-slate-200 bg-slate-50 text-slate-600",
  accepted: "border-emerald-200 bg-emerald-50 text-emerald-700",
  rejected: "border-red-200 bg-red-50 text-red-700",
  needs_changes: "border-amber-200 bg-amber-50 text-amber-700",
};

const REVIEW_OPTIONS: ReviewDecision[] = ["accepted", "needs_changes", "rejected"];

// 把后端 summary_json(已脱敏的 {blockers, warnings})转成可读摘要行。
function summarizeArchive(summaryJson: string): string[] {
  try {
    const parsed = JSON.parse(summaryJson || "{}") as { blockers?: string[]; warnings?: string[] };
    const blockers = Array.isArray(parsed.blockers) ? parsed.blockers : [];
    const warnings = Array.isArray(parsed.warnings) ? parsed.warnings : [];
    const lines = [
      ...blockers.map((b) => `阻塞:${b}`),
      ...warnings.map((w) => `提醒:${w}`),
    ];
    return lines.length > 0 ? lines : ["无阻塞 / 提醒摘要。"];
  } catch {
    return ["摘要解析失败。"];
  }
}

function emptyDraft(): ManualDraft {
  const out: ManualDraft = {};
  for (const check of REQUIRED_RELEASE_EVIDENCE_CHECKS) {
    out[check.id] = { status: "pending", evidence: "", owner: "" };
  }
  return out;
}

// 发布证据面板(可操作):值班人逐项填写真机/生产人工证据,本地草稿存 localStorage,
// 实时重算就绪结论,复制时由 buildReleaseEvidence 统一脱敏,绝不把 token 带进剪贴板。
export default function MediaReleaseEvidencePanel({
  preflight,
  environment,
  acceptedEvidence = false,
}: {
  preflight: ReleaseEvidencePreflight;
  environment: string;
  acceptedEvidence?: boolean;
}) {
  const [mounted, setMounted] = useState(false);
  const [operator, setOperator] = useState("");
  const [generatedAt, setGeneratedAt] = useState("");
  const [manual, setManual] = useState<ManualDraft>(emptyDraft);
  const [copied, setCopied] = useState(false);
  const [copyFailed, setCopyFailed] = useState(false);
  const [archiving, setArchiving] = useState(false);
  const [archiveNote, setArchiveNote] = useState<{ tone: "ok" | "error"; text: string } | null>(null);
  const [archives, setArchives] = useState<ArchiveRow[]>([]);
  const [archivesState, setArchivesState] = useState<"loading" | "backend" | "unconfigured" | "error">("loading");
  const [expandedId, setExpandedId] = useState<string | null>(null);
  const [detail, setDetail] = useState<Record<string, ArchiveDetailState>>({});
  const [reviewDraft, setReviewDraft] = useState<Record<string, { reviewer: string; decision: ReviewDecision; note: string }>>({});
  const [reviewBusy, setReviewBusy] = useState<string | null>(null);
  const [reviewMsg, setReviewMsg] = useState<Record<string, { tone: "ok" | "error"; text: string }>>({});
  const [reviews, setReviews] = useState<Record<string, ReviewsState>>({});

  // 挂载后再读本地草稿并打时间戳,避免 SSR/客户端首帧不一致(hydration mismatch)。
  useEffect(() => {
    setMounted(true);
    setGeneratedAt(new Date().toISOString());
    try {
      const raw = window.localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const saved = JSON.parse(raw) as { operator?: string; manual?: ManualDraft };
        if (saved.operator) setOperator(saved.operator);
        if (saved.manual) setManual({ ...emptyDraft(), ...saved.manual });
      }
    } catch {
      /* 本地草稿损坏时忽略,回退到空草稿。 */
    }
  }, []);

  // 任一改动落本地草稿(仅在挂载后),刷新/换页不丢。
  useEffect(() => {
    if (!mounted) return;
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify({ operator, manual }));
    } catch {
      /* 隐私模式或配额满时忽略写入。 */
    }
  }, [mounted, operator, manual]);

  const evidence = useMemo(
    () =>
      buildReleaseEvidence({
        generatedAt: generatedAt || undefined,
        operator: operator || undefined,
        environment,
        preflight,
        manualChecks: manual,
      }),
    [generatedAt, operator, environment, preflight, manual],
  );

  function setStatus(id: string, status: ReleaseEvidenceStatus) {
    setManual((prev) => ({ ...prev, [id]: { ...prev[id], status } }));
    setCopied(false);
    setCopyFailed(false);
  }
  function setField(id: string, key: "evidence" | "owner", value: string) {
    setManual((prev) => ({ ...prev, [id]: { ...prev[id], [key]: value } }));
    setCopied(false);
    setCopyFailed(false);
  }
  function clearDraft() {
    setManual(emptyDraft());
    setOperator("");
    setGeneratedAt(new Date().toISOString());
    setCopied(false);
    setCopyFailed(false);
    try {
      window.localStorage.removeItem(STORAGE_KEY);
    } catch {
      /* 忽略 */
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
  async function copyEvidence() {
    let ok = false;
    try {
      await navigator.clipboard.writeText(evidence.copyText);
      ok = true;
    } catch {
      // 安全上下文缺失 / 无权限时,退回 execCommand 选区复制。
      ok = fallbackCopy(evidence.copyText);
    }
    if (ok) {
      setCopied(true);
      setCopyFailed(false);
      window.setTimeout(() => setCopied(false), 1800);
    } else {
      setCopyFailed(true);
    }
  }

  async function archiveEvidence() {
    setArchiving(true);
    setArchiveNote(null);
    try {
      const res = await fetch("/api/admin/media/release-evidence", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          operator: evidence.operator,
          environment: evidence.environment,
          conclusion: evidence.conclusion,
          ready: evidence.ready,
          blockers: evidence.blockers,
          warnings: evidence.warnings,
          // 已脱敏的证据正文;服务端会再脱敏一次。
          evidenceText: evidence.copyText,
        }),
      });
      const json = (await res.json().catch(() => ({}))) as { archive?: { id?: string; archived_at?: string }; error?: string };
      if (!res.ok) {
        setArchiveNote({ tone: "error", text: json.error ?? `归档失败(${res.status})` });
      } else {
        const at = json.archive?.archived_at ? new Date(json.archive.archived_at).toLocaleString() : "";
        setArchiveNote({ tone: "ok", text: `已归档到后端(#${json.archive?.id?.slice(0, 8) ?? "?"} · ${at})。` });
        void loadArchives(); // 归档成功后自动刷新历史列表
      }
    } catch {
      setArchiveNote({ tone: "error", text: "无法连接后端,归档失败。" });
    } finally {
      setArchiving(false);
    }
  }

  async function loadArchives() {
    setArchivesState("loading");
    try {
      const res = await fetch("/api/admin/media/release-evidence", { cache: "no-store" });
      if (!res.ok) {
        setArchivesState("error");
        return;
      }
      const json = (await res.json().catch(() => ({}))) as { archives?: ArchiveRow[]; source?: string };
      setArchives(Array.isArray(json.archives) ? json.archives : []);
      // source=mock 表示后端未配置(remote 没有 BASE/TOKEN),诚实区分"未配置"与"配置了但还没有归档"。
      setArchivesState(json.source === "backend" ? "backend" : "unconfigured");
    } catch {
      setArchivesState("error");
    }
  }

  // 挂载后拉取最近归档(仅客户端,带登录态走同源代理)。
  useEffect(() => {
    void loadArchives();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function loadReviews(id: string) {
    setReviews((prev) => ({ ...prev, [id]: { status: "loading" } }));
    try {
      const res = await fetch(`/api/admin/media/release-evidence/${encodeURIComponent(id)}/reviews`, { cache: "no-store" });
      const json = (await res.json().catch(() => ({}))) as { reviews?: ReviewRow[]; error?: string };
      if (!res.ok) {
        setReviews((prev) => ({ ...prev, [id]: { status: "error", message: json.error ?? `读取失败(${res.status})` } }));
        return;
      }
      setReviews((prev) => ({ ...prev, [id]: { status: "ready", rows: Array.isArray(json.reviews) ? json.reviews : [] } }));
    } catch {
      setReviews((prev) => ({ ...prev, [id]: { status: "error", message: "无法连接后端,读取审批历史失败。" } }));
    }
  }

  async function toggleDetail(id: string) {
    if (expandedId === id) {
      setExpandedId(null);
      return;
    }
    setExpandedId(id);
    void loadReviews(id); // 展开即拉审批历史时间线
    if (detail[id]?.status === "ready") return; // 已缓存
    setDetail((prev) => ({ ...prev, [id]: { status: "loading" } }));
    try {
      const res = await fetch(`/api/admin/media/release-evidence/${encodeURIComponent(id)}`, { cache: "no-store" });
      const json = (await res.json().catch(() => ({}))) as { archive?: ArchiveDetail; error?: string };
      if (!res.ok || !json.archive) {
        setDetail((prev) => ({ ...prev, [id]: { status: "error", message: json.error ?? `读取失败(${res.status})` } }));
        return;
      }
      setDetail((prev) => ({ ...prev, [id]: { status: "ready", row: json.archive as ArchiveDetail } }));
    } catch {
      setDetail((prev) => ({ ...prev, [id]: { status: "error", message: "无法连接后端,读取失败。" } }));
    }
  }

  function setReviewField(id: string, key: "reviewer" | "decision" | "note", value: string) {
    setReviewDraft((prev) => {
      const cur = prev[id] ?? { reviewer: "", decision: "accepted" as ReviewDecision, note: "" };
      return { ...prev, [id]: { ...cur, [key]: value } };
    });
    setReviewMsg((prev) => ({ ...prev, [id]: undefined as unknown as { tone: "ok" | "error"; text: string } }));
  }

  async function submitReview(id: string) {
    const draft = reviewDraft[id] ?? { reviewer: "", decision: "accepted" as ReviewDecision, note: "" };
    if (draft.reviewer.trim().length === 0) {
      setReviewMsg((prev) => ({ ...prev, [id]: { tone: "error", text: "请填写审批人。" } }));
      return;
    }
    if ((draft.decision === "rejected" || draft.decision === "needs_changes") && draft.note.trim().length === 0) {
      setReviewMsg((prev) => ({ ...prev, [id]: { tone: "error", text: "退回 / 需修改 时必须填写审批意见。" } }));
      return;
    }
    setReviewBusy(id);
    setReviewMsg((prev) => ({ ...prev, [id]: undefined as unknown as { tone: "ok" | "error"; text: string } }));
    try {
      const res = await fetch(`/api/admin/media/release-evidence/${encodeURIComponent(id)}/review`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ reviewer: draft.reviewer, decision: draft.decision, note: draft.note }),
      });
      const json = (await res.json().catch(() => ({}))) as { archive?: ArchiveDetail; error?: string };
      if (!res.ok || !json.archive) {
        setReviewMsg((prev) => ({ ...prev, [id]: { tone: "error", text: json.error ?? `审批失败(${res.status})` } }));
        return;
      }
      const archive = json.archive;
      setReviewMsg((prev) => ({ ...prev, [id]: { tone: "ok", text: `已提交审批:${REVIEW_LABEL[archive.review_decision]}。` } }));
      setDetail((prev) => ({ ...prev, [id]: { status: "ready", row: archive } }));
      void loadReviews(id); // 刷新审批历史时间线
      void loadArchives(); // 刷新列表 badge
    } catch {
      setReviewMsg((prev) => ({ ...prev, [id]: { tone: "error", text: "无法连接后端,审批失败。" } }));
    } finally {
      setReviewBusy(null);
    }
  }

  const conclusion = evidence.conclusion;

  return (
    <div className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
      <div className="flex items-center justify-between">
        <div className="text-xs text-muted">发布证据(可操作)</div>
        <span className={`rounded-full border px-2.5 py-1 text-xs font-semibold ${CONCLUSION_CLS[conclusion] ?? CONCLUSION_CLS.BLOCKED}`}>
          {CONCLUSION_LABEL[conclusion] ?? CONCLUSION_LABEL.BLOCKED}
          {evidence.blockers.length > 0 ? ` · ${evidence.blockers.length} 项待补` : ""}
        </span>
      </div>

      {/* RC 门禁前置:必须存在被接受(accepted)的发布证据归档 */}
      <div
        className={`mt-3 rounded-xl border px-3 py-2 text-[11px] ${
          acceptedEvidence
            ? "border-emerald-200 bg-emerald-50 text-emerald-800"
            : "border-red-200 bg-red-50 text-red-800"
        }`}
      >
        <span className="font-semibold">发布门禁 · accepted evidence required:</span>{" "}
        {acceptedEvidence
          ? "found —— 已存在被接受的发布证据归档,满足该前置条件。"
          : "missing —— 尚无被接受(accepted)的发布证据归档,RC 不可通过;请在下方归档并审批通过。"}
      </div>

      <div className="mt-3 flex flex-wrap items-center gap-2">
        <label className="text-[11px] text-muted">值班人</label>
        <input
          className="h-7 flex-1 min-w-[140px] rounded-lg border border-black/5 bg-slate-50 px-2 text-xs text-ink outline-none"
          placeholder="填写发布值班人(勿写 token)"
          value={operator}
          onChange={(e) => {
            setOperator(e.target.value);
            setCopied(false);
            setCopyFailed(false);
          }}
        />
      </div>
      <div className="mt-2 rounded-xl border border-sky-100 bg-sky-50 px-3 py-2 text-[11px] leading-relaxed text-sky-800">
        本机草稿:只保存在当前浏览器 localStorage,不是后端归档。正式发布前仍需把下方脱敏证据文本保存到发布记录。
      </div>

      <ul className="mt-3 space-y-3">
        {evidence.checks.map((c) => (
          <li key={c.id} className="rounded-xl border border-black/5 bg-slate-50/60 p-3">
            <div className="flex items-start justify-between gap-2">
              <div>
                <div className="text-xs font-semibold text-ink">{c.label}</div>
                <div className="mt-0.5 text-[11px] text-muted">{c.hint}</div>
              </div>
              <div className="flex shrink-0 gap-1">
                {STATUS_OPTIONS.map((opt) => (
                  <button
                    key={opt.value}
                    type="button"
                    onClick={() => setStatus(c.id, opt.value)}
                    className={`rounded-md border px-2 py-0.5 text-[10px] font-semibold transition ${
                      c.status === opt.value ? opt.cls : "border-transparent bg-white text-slate-400 hover:text-slate-600"
                    }`}
                  >
                    {opt.label}
                  </button>
                ))}
              </div>
            </div>
            <textarea
              aria-label={`${c.label} 证据`}
              className="mt-2 h-14 w-full resize-none rounded-lg border border-black/5 bg-white p-2 text-[11px] text-slate-700 outline-none"
              placeholder="粘贴证据(机型/时间/ID/截图链接);勿粘贴真实 token、密钥或隐私数据"
              value={manual[c.id]?.evidence ?? ""}
              onChange={(e) => setField(c.id, "evidence", e.target.value)}
            />
            <input
              aria-label={`${c.label} 责任人`}
              className="mt-1.5 h-7 w-full rounded-lg border border-black/5 bg-white px-2 text-[11px] text-slate-700 outline-none"
              placeholder="责任人(可选)"
              value={manual[c.id]?.owner ?? ""}
              onChange={(e) => setField(c.id, "owner", e.target.value)}
            />
          </li>
        ))}
      </ul>

      {(evidence.blockers.length > 0 || evidence.warnings.length > 0) && (
        <div className="mt-3 grid gap-2 sm:grid-cols-2">
          <div className="rounded-xl border border-red-100 bg-red-50/60 p-2.5">
            <div className="text-[11px] font-semibold text-red-700">阻塞项</div>
            <ul className="mt-1 space-y-0.5">
              {evidence.blockers.length > 0 ? (
                evidence.blockers.map((b, i) => (
                  <li key={i} className="text-[11px] text-red-700/90">· {b}</li>
                ))
              ) : (
                <li className="text-[11px] text-muted">· 无</li>
              )}
            </ul>
          </div>
          <div className="rounded-xl border border-amber-100 bg-amber-50/60 p-2.5">
            <div className="text-[11px] font-semibold text-amber-700">提醒项</div>
            <ul className="mt-1 space-y-0.5">
              {evidence.warnings.length > 0 ? (
                evidence.warnings.map((w, i) => (
                  <li key={i} className="text-[11px] text-amber-700/90">· {w}</li>
                ))
              ) : (
                <li className="text-[11px] text-muted">· 无</li>
              )}
            </ul>
          </div>
        </div>
      )}

      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex items-center justify-between gap-3">
          <div className="text-[11px] font-semibold text-muted">证据文本(复制即脱敏)</div>
          <div className="flex gap-2">
            <button
              type="button"
              onClick={clearDraft}
              className="rounded-lg border border-black/5 bg-white px-2.5 py-1 text-[11px] font-semibold text-slate-500 hover:text-slate-700"
            >
              清空草稿
            </button>
            <button
              type="button"
              onClick={copyEvidence}
              className="rounded-lg border border-ink/10 bg-ink px-2.5 py-1 text-[11px] font-semibold text-white hover:opacity-90"
            >
              {copied ? "已复制 ✓" : "复制证据"}
            </button>
            <button
              type="button"
              onClick={archiveEvidence}
              disabled={archiving}
              className="rounded-lg border border-emerald-200 bg-emerald-50 px-2.5 py-1 text-[11px] font-semibold text-emerald-700 hover:bg-emerald-100 disabled:opacity-50"
            >
              {archiving ? "归档中…" : "归档到后端"}
            </button>
          </div>
        </div>
        {copyFailed && (
          <div className="mt-2 rounded-lg border border-amber-100 bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
            浏览器未允许自动复制,请手动复制下方证据文本;内容已由生成器脱敏。
          </div>
        )}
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
        <textarea
          aria-label="Kwils 媒体发布证据文本"
          className="mt-2 h-44 w-full resize-none rounded-xl border border-black/5 bg-slate-50 p-3 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
          readOnly
          value={evidence.copyText}
        />
      </div>

      <div className="mt-3 border-t border-black/5 pt-3">
        <div className="flex items-center justify-between gap-3">
          <div className="text-[11px] font-semibold text-muted">最近归档记录(后端)</div>
          <button
            type="button"
            onClick={loadArchives}
            disabled={archivesState === "loading"}
            className="rounded-lg border border-black/5 bg-white px-2.5 py-1 text-[11px] font-semibold text-slate-500 hover:text-slate-700 disabled:opacity-50"
          >
            {archivesState === "loading" ? "刷新中…" : "刷新"}
          </button>
        </div>

        {archivesState === "loading" && <div className="mt-2 text-[11px] text-muted">正在读取归档记录…</div>}
        {archivesState === "error" && (
          <div className="mt-2 rounded-lg border border-amber-100 bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
            读取归档记录失败,请稍后点「刷新」重试。
          </div>
        )}
        {archivesState === "unconfigured" && (
          <div className="mt-2 rounded-lg border border-sky-100 bg-sky-50 px-3 py-2 text-[11px] text-sky-800">
            后端未配置,暂无历史归档。配置 KWILS_API_BASE_URL 后归档将写入真实后端并在此列出。
          </div>
        )}
        {archivesState === "backend" && archives.length === 0 && (
          <div className="mt-2 text-[11px] text-muted">后端已连接,暂无归档记录。</div>
        )}

        {archivesState === "backend" && archives.length > 0 && (
          <ul className="mt-2 space-y-1.5">
            {archives.slice(0, 5).map((a) => {
              const d = detail[a.id];
              const open = expandedId === a.id;
              return (
                <li key={a.id} className="rounded-xl border border-black/5 bg-slate-50/60">
                  <button
                    type="button"
                    onClick={() => toggleDetail(a.id)}
                    className="flex w-full items-center justify-between gap-2 px-3 py-2 text-left"
                  >
                    <span className="flex flex-wrap items-center gap-2 text-[11px]">
                      <span className="font-mono text-[10px] text-slate-400">#{a.id.slice(0, 8)}</span>
                      <span className="text-slate-600">{new Date(a.archived_at).toLocaleString()}</span>
                      <span className="text-slate-500">· {a.operator || "未填操作人"}</span>
                      <span className="text-slate-500">· {a.environment || "未填环境"}</span>
                      <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${CONCLUSION_CLS[a.conclusion] ?? CONCLUSION_CLS.BLOCKED}`}>
                        {CONCLUSION_LABEL[a.conclusion] ?? a.conclusion}
                      </span>
                      <span className="text-slate-500">{a.ready ? "ready ✓" : "未就绪"}</span>
                      <span className="text-red-600/80">阻塞 {a.blocker_count}</span>
                      <span className="text-amber-600/80">提醒 {a.warning_count}</span>
                      <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${REVIEW_CLS[a.review_decision] ?? REVIEW_CLS.pending}`}>
                        {REVIEW_LABEL[a.review_decision] ?? "待审批"}
                      </span>
                    </span>
                    <span className="shrink-0 text-[11px] text-slate-400">{open ? "收起 ▲" : "展开 ▼"}</span>
                  </button>
                  {open && (
                    <div className="border-t border-black/5 px-3 py-2">
                      {(!d || d.status === "loading") && <div className="text-[11px] text-muted">正在读取详情…</div>}
                      {d?.status === "error" && <div className="text-[11px] text-amber-800">{d.message}</div>}
                      {d?.status === "ready" && (
                        <>
                          <div className="text-[10px] font-semibold text-muted">脱敏证据正文</div>
                          <textarea
                            aria-label={`归档 ${a.id} 脱敏证据正文`}
                            className="mt-1 h-40 w-full resize-none rounded-lg border border-black/5 bg-white p-2 font-mono text-[10px] leading-relaxed text-slate-700 outline-none"
                            readOnly
                            value={d.row.evidence_text}
                          />
                          <div className="mt-2 text-[10px] font-semibold text-muted">摘要(blockers / warnings)</div>
                          <ul className="mt-1 space-y-0.5">
                            {summarizeArchive(d.row.summary_json).map((line, i) => (
                              <li key={i} className="text-[11px] text-slate-600">· {line}</li>
                            ))}
                          </ul>

                          <div className="mt-3 rounded-lg border border-black/5 bg-white p-2.5">
                            <div className="flex items-center justify-between gap-2">
                              <div className="text-[10px] font-semibold text-muted">审批 / 签字</div>
                              <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${REVIEW_CLS[d.row.review_decision] ?? REVIEW_CLS.pending}`}>
                                当前:{REVIEW_LABEL[d.row.review_decision] ?? "待审批"}
                              </span>
                            </div>
                            {d.row.review_decision !== "pending" && (
                              <div className="mt-1 text-[10px] text-slate-500">
                                {d.row.reviewer || "未知审批人"}
                                {d.row.reviewed_at ? ` · ${new Date(d.row.reviewed_at).toLocaleString()}` : ""}
                                {d.row.review_note ? ` · ${d.row.review_note}` : ""}
                              </div>
                            )}

                            <div className="mt-2 flex flex-wrap items-center gap-2">
                              <input
                                aria-label={`归档 ${a.id} 审批人`}
                                className="h-7 min-w-[120px] flex-1 rounded-lg border border-black/5 bg-slate-50 px-2 text-[11px] text-ink outline-none"
                                placeholder="审批人(必填,勿写 token)"
                                value={reviewDraft[a.id]?.reviewer ?? ""}
                                onChange={(e) => setReviewField(a.id, "reviewer", e.target.value)}
                              />
                              <select
                                aria-label={`归档 ${a.id} 审批决定`}
                                className="h-7 rounded-lg border border-black/5 bg-slate-50 px-2 text-[11px] text-ink outline-none"
                                value={reviewDraft[a.id]?.decision ?? "accepted"}
                                onChange={(e) => setReviewField(a.id, "decision", e.target.value)}
                              >
                                {REVIEW_OPTIONS.map((opt) => (
                                  <option key={opt} value={opt}>{REVIEW_LABEL[opt]}</option>
                                ))}
                              </select>
                            </div>
                            <textarea
                              aria-label={`归档 ${a.id} 审批意见`}
                              className="mt-1.5 h-12 w-full resize-none rounded-lg border border-black/5 bg-slate-50 p-2 text-[11px] text-slate-700 outline-none"
                              placeholder="审批意见(退回 / 需修改时必填;勿写 token、密钥)"
                              value={reviewDraft[a.id]?.note ?? ""}
                              onChange={(e) => setReviewField(a.id, "note", e.target.value)}
                            />
                            <div className="mt-1.5 flex items-center justify-between gap-2">
                              {reviewMsg[a.id] ? (
                                <span className={`text-[11px] ${reviewMsg[a.id].tone === "ok" ? "text-emerald-700" : "text-amber-800"}`}>
                                  {reviewMsg[a.id].text}
                                </span>
                              ) : <span />}
                              <button
                                type="button"
                                onClick={() => submitReview(a.id)}
                                disabled={reviewBusy === a.id}
                                className="rounded-lg border border-ink/10 bg-ink px-2.5 py-1 text-[11px] font-semibold text-white hover:opacity-90 disabled:opacity-50"
                              >
                                {reviewBusy === a.id ? "提交中…" : "提交审批"}
                              </button>
                            </div>

                            <div className="mt-3 border-t border-black/5 pt-2">
                              <div className="text-[10px] font-semibold text-muted">审批历史(审计时间线)</div>
                              {(!reviews[a.id] || reviews[a.id].status === "loading") && (
                                <div className="mt-1 text-[11px] text-muted">正在读取审批历史…</div>
                              )}
                              {reviews[a.id]?.status === "error" && (
                                <div className="mt-1 text-[11px] text-amber-800">{(reviews[a.id] as { message: string }).message}</div>
                              )}
                              {reviews[a.id]?.status === "ready" && (
                                (reviews[a.id] as { rows: ReviewRow[] }).rows.length === 0 ? (
                                  <div className="mt-1 text-[11px] text-muted">尚无审批记录。</div>
                                ) : (
                                  <ol className="mt-1 space-y-1">
                                    {(reviews[a.id] as { rows: ReviewRow[] }).rows.map((rv) => (
                                      <li key={rv.id} className="flex flex-wrap items-center gap-2 text-[11px]">
                                        <span className="text-slate-400">{new Date(rv.created_at).toLocaleString()}</span>
                                        <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${REVIEW_CLS[rv.decision] ?? REVIEW_CLS.pending}`}>
                                          {REVIEW_LABEL[rv.decision] ?? rv.decision}
                                        </span>
                                        <span className="text-slate-600">{rv.reviewer || "未知审批人"}</span>
                                        {rv.note && <span className="text-slate-500">— {rv.note}</span>}
                                      </li>
                                    ))}
                                  </ol>
                                )
                              )}
                            </div>
                          </div>
                        </>
                      )}
                    </div>
                  )}
                </li>
              );
            })}
          </ul>
        )}
      </div>
    </div>
  );
}
