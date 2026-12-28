"use client";

import { useCallback, useEffect, useState } from "react";
import { useRouter } from "next/navigation";

// Release Check 单项面板:从真实后端读取/编辑/保存单项状态与证据,并展示审计历史。
// token 只在服务端代理注入;后端未配置时诚实降级(演示种子 + 保存失败提示),不假装落库。

type Item = {
  id: string;
  area?: string;
  check?: string;
  priority?: string;
  status?: string;
  owner?: string;
  evidence?: string;
  notes?: string;
  updated_by?: string;
  updated_at?: string;
};

type HistoryRow = {
  id: string;
  status: string;
  severity: string;
  owner: string;
  evidence: string;
  notes: string;
  updated_by: string;
  created_at: string;
};

type HistoryState =
  | { status: "loading" }
  | { status: "error"; message: string }
  | { status: "ready"; rows: HistoryRow[] };

const STATUS_OPTIONS = ["通过", "P1 跟进", "P0 阻塞", "范围排除", "待办"];

const STATUS_CLS: Record<string, string> = {
  "通过": "border-emerald-200 bg-emerald-50 text-emerald-700",
  "P1 跟进": "border-amber-200 bg-amber-50 text-amber-700",
  "P0 阻塞": "border-red-200 bg-red-50 text-red-700",
  "范围排除": "border-slate-200 bg-slate-50 text-slate-600",
  "待办": "border-slate-200 bg-slate-50 text-slate-600",
};

type Draft = { status: string; owner: string; evidence: string; notes: string };

export default function ReleaseCheckPanel() {
  const router = useRouter();
  const [items, setItems] = useState<Item[]>([]);
  const [source, setSource] = useState<"backend" | "mock" | null>(null);
  const [state, setState] = useState<"loading" | "ready" | "error">("loading");
  const [operator, setOperator] = useState("");
  const [drafts, setDrafts] = useState<Record<string, Draft>>({});
  const [busy, setBusy] = useState<string | null>(null);
  const [msg, setMsg] = useState<Record<string, { tone: "ok" | "error"; text: string }>>({});
  const [expanded, setExpanded] = useState<string | null>(null);
  const [history, setHistory] = useState<Record<string, HistoryState>>({});

  const load = useCallback(async () => {
    setState("loading");
    try {
      const res = await fetch("/api/admin/release-check/items", { cache: "no-store" });
      if (!res.ok) {
        setState("error");
        return;
      }
      const json = (await res.json()) as { items?: Item[]; source?: "backend" | "mock" };
      const rows = Array.isArray(json.items) ? json.items : [];
      setItems(rows);
      setSource(json.source ?? "mock");
      setDrafts(
        Object.fromEntries(
          rows.map((r) => [r.id, {
            status: String(r.status ?? "待办"),
            owner: String(r.owner ?? ""),
            evidence: String(r.evidence ?? ""),
            notes: String(r.notes ?? ""),
          }])
        )
      );
      setState("ready");
    } catch {
      setState("error");
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  function setField(id: string, key: keyof Draft, value: string) {
    setDrafts((prev) => ({ ...prev, [id]: { ...prev[id], [key]: value } }));
    setMsg((prev) => ({ ...prev, [id]: undefined as unknown as { tone: "ok" | "error"; text: string } }));
  }

  async function save(item: Item) {
    const d = drafts[item.id];
    if (!d) return;
    if (operator.trim().length === 0) {
      setMsg((prev) => ({ ...prev, [item.id]: { tone: "error", text: "请先在顶部填写操作人(updatedBy)。" } }));
      return;
    }
    setBusy(item.id);
    setMsg((prev) => ({ ...prev, [item.id]: undefined as unknown as { tone: "ok" | "error"; text: string } }));
    try {
      const res = await fetch(`/api/admin/release-check/items/${encodeURIComponent(item.id)}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          status: d.status,
          severity: item.priority,
          owner: d.owner,
          evidence: d.evidence,
          notes: d.notes,
          updatedBy: operator,
        }),
      });
      const json = (await res.json().catch(() => ({}))) as { item?: Item; error?: string };
      if (!res.ok || !json.item) {
        setMsg((prev) => ({ ...prev, [item.id]: { tone: "error", text: json.error ?? `保存失败(${res.status})` } }));
        return;
      }
      setMsg((prev) => ({ ...prev, [item.id]: { tone: "ok", text: "已保存到后端并记入审计历史。" } }));
      setItems((prev) => prev.map((r) => (r.id === item.id ? { ...r, ...json.item } : r)));
      if (expanded === item.id) void loadHistory(item.id);
      router.refresh(); // 重算整页 RC 发布结论
    } catch {
      setMsg((prev) => ({ ...prev, [item.id]: { tone: "error", text: "无法连接后端,保存失败。" } }));
    } finally {
      setBusy(null);
    }
  }

  async function loadHistory(id: string) {
    setHistory((prev) => ({ ...prev, [id]: { status: "loading" } }));
    try {
      const res = await fetch(`/api/admin/release-check/items/${encodeURIComponent(id)}/history`, { cache: "no-store" });
      const json = (await res.json().catch(() => ({}))) as { history?: HistoryRow[]; error?: string };
      if (!res.ok) {
        setHistory((prev) => ({ ...prev, [id]: { status: "error", message: json.error ?? `读取失败(${res.status})` } }));
        return;
      }
      setHistory((prev) => ({ ...prev, [id]: { status: "ready", rows: Array.isArray(json.history) ? json.history : [] } }));
    } catch {
      setHistory((prev) => ({ ...prev, [id]: { status: "error", message: "无法连接后端,读取历史失败。" } }));
    }
  }

  function toggleHistory(id: string) {
    if (expanded === id) {
      setExpanded(null);
      return;
    }
    setExpanded(id);
    if (history[id]?.status !== "ready") void loadHistory(id);
  }

  if (state === "loading") {
    return <div className="rounded-2xl border border-black/5 bg-white p-10 text-center text-muted shadow-sm">加载发布检查单项…</div>;
  }
  if (state === "error") {
    return (
      <div className="rounded-2xl border border-red-500/10 bg-white p-10 text-center shadow-sm">
        <div className="text-sm font-semibold text-red-500">发布检查单项加载失败</div>
        <button onClick={() => void load()} className="mt-4 rounded-lg bg-sport px-4 py-2 text-xs font-bold text-white">重试</button>
      </div>
    );
  }

  return (
    <div className="rounded-2xl border border-black/5 bg-white shadow-sm">
      <div className="flex flex-wrap items-center gap-3 border-b border-black/5 p-4">
        <div className="text-sm font-bold text-ink">发布检查单项(可编辑 · 真实持久化)</div>
        <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${source === "backend" ? "bg-mint/15 text-emerald-600" : "bg-highlight/15 text-amber-600"}`}>
          {source === "backend" ? "真实后端" : "演示种子(后端未配置)"}
        </span>
        <label className="ml-auto text-[11px] text-muted">操作人</label>
        <input
          value={operator}
          onChange={(e) => setOperator(e.target.value)}
          placeholder="updatedBy(必填,勿写 token)"
          className="h-8 w-48 rounded-lg border border-black/10 bg-fog px-2 text-xs outline-none focus:border-sport"
        />
      </div>

      {source === "mock" && (
        <div className="mx-4 mt-4 rounded-lg border border-sky-100 bg-sky-50 px-3 py-2 text-[11px] text-sky-800">
          后端未配置:以下为本地演示种子,保存不会落库(会诚实报错)。配置 KWILS_API_BASE_URL 后即写入 SQLite 并记审计历史。
        </div>
      )}

      <ul className="divide-y divide-black/5">
        {items.map((item) => {
          const d = drafts[item.id] ?? { status: "待办", owner: "", evidence: "", notes: "" };
          const m = msg[item.id];
          const open = expanded === item.id;
          const h = history[item.id];
          return (
            <li key={item.id} className="p-4">
              <div className="flex flex-wrap items-center gap-2">
                <span className="text-sm font-semibold text-ink">{String(item.area ?? "")}</span>
                <span className="text-sm text-ink/80">{String(item.check ?? "")}</span>
                {item.priority ? <span className="rounded-md bg-black/5 px-2 py-0.5 text-[10px] text-muted">{String(item.priority)}</span> : null}
                <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${STATUS_CLS[String(item.status ?? "")] ?? STATUS_CLS["待办"]}`}>
                  {String(item.status ?? "待办")}
                </span>
                {item.updated_by ? (
                  <span className="text-[10px] text-muted">最近:{item.updated_by}{item.updated_at ? ` · ${new Date(String(item.updated_at)).toLocaleString()}` : ""}</span>
                ) : null}
                <button
                  type="button"
                  onClick={() => toggleHistory(item.id)}
                  className="ml-auto rounded-lg border border-black/10 px-2 py-1 text-[11px] font-semibold text-slate-500 hover:text-slate-700"
                >
                  {open ? "收起历史 ▲" : "审计历史 ▼"}
                </button>
              </div>

              <div className="mt-2 grid gap-2 sm:grid-cols-[140px_1fr]">
                <select
                  aria-label={`${item.id} 状态`}
                  value={d.status}
                  onChange={(e) => setField(item.id, "status", e.target.value)}
                  className="h-8 rounded-lg border border-black/10 bg-fog px-2 text-xs outline-none focus:border-sport"
                >
                  {STATUS_OPTIONS.map((s) => <option key={s} value={s}>{s}</option>)}
                </select>
                <input
                  aria-label={`${item.id} 责任人`}
                  value={d.owner}
                  onChange={(e) => setField(item.id, "owner", e.target.value)}
                  placeholder="责任人"
                  className="h-8 rounded-lg border border-black/10 bg-fog px-2 text-xs outline-none focus:border-sport"
                />
              </div>
              <textarea
                aria-label={`${item.id} 证据`}
                value={d.evidence}
                onChange={(e) => setField(item.id, "evidence", e.target.value)}
                placeholder="证据说明(机型/时间/ID/截图链接;勿写真实 token、密钥)"
                className="mt-2 h-14 w-full resize-none rounded-lg border border-black/10 bg-fog p-2 text-[11px] outline-none focus:border-sport"
              />
              <textarea
                aria-label={`${item.id} 备注`}
                value={d.notes}
                onChange={(e) => setField(item.id, "notes", e.target.value)}
                placeholder="备注(可选)"
                className="mt-1.5 h-10 w-full resize-none rounded-lg border border-black/10 bg-fog p-2 text-[11px] outline-none focus:border-sport"
              />
              <div className="mt-1.5 flex items-center justify-between gap-2">
                {m ? (
                  <span className={`text-[11px] ${m.tone === "ok" ? "text-emerald-700" : "text-amber-800"}`}>{m.text}</span>
                ) : <span />}
                <button
                  type="button"
                  onClick={() => void save(item)}
                  disabled={busy === item.id}
                  className="rounded-lg border border-ink/10 bg-ink px-3 py-1.5 text-[11px] font-semibold text-white hover:opacity-90 disabled:opacity-50"
                >
                  {busy === item.id ? "保存中…" : "保存单项"}
                </button>
              </div>

              {open && (
                <div className="mt-2 rounded-lg border border-black/5 bg-fog/40 p-2.5">
                  <div className="text-[10px] font-semibold text-muted">审计历史(append-only,最新在前)</div>
                  {(!h || h.status === "loading") && <div className="mt-1 text-[11px] text-muted">读取历史…</div>}
                  {h?.status === "error" && <div className="mt-1 text-[11px] text-amber-800">{h.message}</div>}
                  {h?.status === "ready" && (
                    h.rows.length === 0 ? (
                      <div className="mt-1 text-[11px] text-muted">尚无修改记录。</div>
                    ) : (
                      <ol className="mt-1 space-y-1">
                        {h.rows.map((row) => (
                          <li key={row.id} className="flex flex-wrap items-center gap-2 text-[11px]">
                            <span className="text-slate-400">{new Date(row.created_at).toLocaleString()}</span>
                            <span className={`rounded-full border px-2 py-0.5 text-[10px] font-semibold ${STATUS_CLS[row.status] ?? STATUS_CLS["待办"]}`}>{row.status}</span>
                            <span className="text-slate-600">{row.updated_by || "未知操作人"}</span>
                            {row.evidence && <span className="text-slate-500">— {row.evidence}</span>}
                          </li>
                        ))}
                      </ol>
                    )
                  )}
                </div>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
