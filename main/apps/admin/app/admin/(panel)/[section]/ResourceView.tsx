"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import type { ResourceColumn, ResourceRow } from "@/lib/admin/data/resources";

interface Filter { label: string; field?: string; value?: string }
interface Action { label: string; value: string; tone?: "ok" | "warn" | "danger" }
interface Config {
  columns: ResourceColumn[];
  filters: Filter[];
  statusKey: string | null;
  actions: Action[];
}

const PAGE_SIZE = 8;

// 状态取值 → 配色
function tone(v: string): string {
  const ok = ["正常", "已发布", "就绪", "已完成", "在线", "营业中", "空闲", "已通过", "已结案", "已质检", "已处理", "低", "已激活", "已推荐", "已同步", "AI 已完成", "已导出", "已生成", "已启用", "通过", "真实 API-ready", "本地可用"];
  const warn = ["待审核", "待处理", "构建中", "排队", "排队中", "维护中", "待数据", "待质检", "进行中", "返工", "中", "草稿", "已暂停", "本地已保存", "上传中", "AI 已排队", "等待上传", "待复核", "校验中", "Beta", "Mock", "P1", "P1 跟进", "Mock/API-ready", "Beta/Blocked", "真机待验收"];
  const danger = ["已封禁", "已隐藏", "已驳回", "失败", "离线", "停用", "已拒绝", "已取消", "已停止", "已下线", "已关闭", "高", "已冻结", "已下架", "上传失败", "导出失败", "已隔离", "已锁定", "Blocked", "P0", "P0 阻塞"];
  const info = ["使用中", "处理中", "灰度", "Beta", "真实", "范围排除", "本次范围排除", "N/A"];
  if (ok.includes(v)) return "bg-mint/15 text-emerald-600";
  if (warn.includes(v)) return "bg-highlight/15 text-amber-600";
  if (danger.includes(v)) return "bg-red-500/12 text-red-500";
  if (info.includes(v)) return "bg-sport/12 text-sport";
  return "bg-black/5 text-muted";
}

function Cell({ col, row }: { col: ResourceColumn; row: ResourceRow }) {
  const raw = row[col.key];
  const v = raw === undefined || raw === null ? "—" : String(raw);
  switch (col.type) {
    case "primary":
      return <span className="font-semibold text-ink">{v}</span>;
    case "muted":
      return <span className="text-muted">{v}</span>;
    case "badge":
      return <span className={`inline-block rounded-full px-2.5 py-0.5 text-xs font-semibold ${tone(v)}`}>{v}</span>;
    case "tags":
      return <span className="inline-block rounded-md bg-sport/10 px-2 py-0.5 text-xs font-medium text-sport">{v}</span>;
    case "metric":
      return <span className="font-bold text-sport">{v}</span>;
    case "progress": {
      const n = Math.max(0, Math.min(100, Number(raw) || 0));
      return (
        <div className="flex items-center gap-2">
          <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-black/10">
            <div className="h-full rounded-full bg-sport" style={{ width: `${n}%` }} />
          </div>
          <span className="w-9 text-right text-xs text-muted">{n}%</span>
        </div>
      );
    }
    default:
      return <span className="text-ink/80">{v}</span>;
  }
}

export default function ResourceView({ slug }: { slug: string }) {
  const [config, setConfig] = useState<Config | null>(null);
  const [rows, setRows] = useState<ResourceRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [q, setQ] = useState("");
  const [filterIdx, setFilterIdx] = useState(0);
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<ResourceRow | null>(null);
  const [busy, setBusy] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [flash, setFlash] = useState<{ tone: "success" | "error"; message: string } | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setLoadError(null);
    setFlash(null);
    try {
      const res = await fetch(`/api/admin/resource/${slug}`, { cache: "no-store" });
      if (!res.ok) {
        const data = await res.json().catch(() => null) as { error?: string } | null;
        setLoadError(data?.error ?? "资源加载失败");
        return;
      }
      const data = await res.json() as { config: Config; rows: ResourceRow[] };
      setConfig(data.config);
      setRows(data.rows);
    } catch {
      setLoadError("无法连接后台资源接口");
    } finally {
      setLoading(false);
    }
  }, [slug]);

  useEffect(() => {
    load();
  }, [load]);

  const filtered = useMemo(() => {
    if (!config) return [];
    let out = rows;
    const f = config.filters[filterIdx];
    if (f?.field && f.value) out = out.filter((r) => String(r[f.field!]) === f.value);
    const kw = q.trim();
    if (kw) {
      out = out.filter((r) =>
        config.columns.some((c) => String(r[c.key] ?? "").includes(kw))
      );
    }
    return out;
  }, [rows, config, filterIdx, q]);

  const totalPages = Math.max(1, Math.ceil(filtered.length / PAGE_SIZE));
  const pageRows = filtered.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE);

  useEffect(() => {
    setPage(1);
  }, [filterIdx, q]);

  async function applyAction(row: ResourceRow, action: Action) {
    if (!config?.statusKey) return;
    const subject = String(row.name ?? row.title ?? row.member ?? row.key ?? row.area ?? row.id);
    const ok = window.confirm(`确认对「${subject}」执行「${action.label}」？`);
    if (!ok) return;
    setBusy(true);
    setFlash(null);
    try {
      const res = await fetch(`/api/admin/resource/${slug}`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ id: row.id, patch: { [config.statusKey]: action.value } }),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => null) as { error?: string } | null;
        setFlash({ tone: "error", message: data?.error ?? "操作失败" });
        return;
      }
      const { row: updated } = await res.json() as { row: ResourceRow };
      setRows((prev) => prev.map((r) => (r.id === updated.id ? updated : r)));
      setSelected(updated);
      setFlash({ tone: "success", message: `已执行：${action.label}` });
    } catch {
      setFlash({ tone: "error", message: "无法连接后台资源接口，操作未完成" });
    } finally {
      setBusy(false);
    }
  }

  const gridCols = useMemo(
    () => (config ? config.columns.map((c) => `${c.width ?? 3}fr`).join(" ") : ""),
    [config]
  );

  if (loading) {
    return <div className="rounded-2xl border border-black/5 bg-white p-10 text-center text-muted shadow-sm">加载中…</div>;
  }

  if (!config) {
    return (
      <div className="rounded-2xl border border-red-500/10 bg-white p-10 text-center shadow-sm">
        <div className="text-sm font-semibold text-red-500">{loadError ?? "资源加载失败"}</div>
        <button onClick={load} className="mt-4 rounded-lg bg-sport px-4 py-2 text-xs font-bold text-white">
          重试
        </button>
      </div>
    );
  }

  return (
    <div className="rounded-2xl border border-black/5 bg-white shadow-sm">
      {/* 工具栏 */}
      <div className="flex flex-wrap items-center gap-3 border-b border-black/5 p-4">
        <div className="relative">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="搜索…"
            className="w-56 rounded-lg border border-black/10 bg-fog px-3 py-2 text-sm outline-none focus:border-sport focus:ring-2 focus:ring-sport/30"
          />
        </div>
        <div className="flex flex-wrap gap-1.5">
          {config.filters.map((f, i) => (
            <button
              key={f.label}
              onClick={() => setFilterIdx(i)}
              className={`rounded-lg px-3 py-1.5 text-xs font-medium transition ${
                filterIdx === i ? "bg-sport text-white" : "bg-fog text-muted hover:text-ink"
              }`}
            >
              {f.label}
            </button>
          ))}
        </div>
        <div className="ml-auto text-xs text-muted">共 {filtered.length} 条</div>
      </div>

      {flash && (
        <div
          className={`mx-4 mt-4 rounded-lg px-3 py-2 text-xs font-semibold ${
            flash.tone === "success" ? "bg-mint/15 text-emerald-600" : "bg-red-500/12 text-red-500"
          }`}
        >
          {flash.message}
        </div>
      )}

      {/* 表头 */}
      <div
        className="grid gap-3 border-b border-black/5 bg-fog/60 px-5 py-2.5 text-xs font-semibold text-muted"
        style={{ gridTemplateColumns: gridCols }}
      >
        {config.columns.map((c) => (
          <div key={c.key}>{c.label}</div>
        ))}
      </div>

      {/* 行 */}
      {pageRows.length === 0 ? (
        <div className="px-5 py-12 text-center text-sm text-muted">没有符合条件的记录</div>
      ) : (
        pageRows.map((row) => (
          <button
            key={row.id}
            onClick={() => setSelected(row)}
            className="grid w-full items-center gap-3 border-b border-black/5 px-5 py-3.5 text-left text-sm transition last:border-0 hover:bg-fog/60"
            style={{ gridTemplateColumns: gridCols }}
          >
            {config.columns.map((c) => (
              <div key={c.key} className="min-w-0 truncate">
                <Cell col={c} row={row} />
              </div>
            ))}
          </button>
        ))
      )}

      {/* 分页 */}
      {totalPages > 1 && (
        <div className="flex items-center justify-end gap-2 p-4 text-sm">
          <button
            disabled={page <= 1}
            onClick={() => setPage((p) => p - 1)}
            className="rounded-lg border border-black/10 px-3 py-1.5 disabled:opacity-40"
          >
            上一页
          </button>
          <span className="text-muted">{page} / {totalPages}</span>
          <button
            disabled={page >= totalPages}
            onClick={() => setPage((p) => p + 1)}
            className="rounded-lg border border-black/10 px-3 py-1.5 disabled:opacity-40"
          >
            下一页
          </button>
        </div>
      )}

      {/* 详情抽屉 */}
      {selected && (
        <div className="fixed inset-0 z-50 flex justify-end" onClick={() => setSelected(null)}>
          <div className="absolute inset-0 bg-black/30" />
          <div
            className="relative h-full w-full max-w-md overflow-y-auto bg-white p-6 shadow-2xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="mb-5 flex items-center justify-between">
              <h3 className="text-lg font-bold">记录详情</h3>
              <button onClick={() => setSelected(null)} className="rounded-lg p-2 text-muted hover:bg-fog">✕</button>
            </div>
            <dl className="space-y-3">
              {config.columns.map((c) => (
                <div key={c.key} className="flex items-start justify-between gap-4 border-b border-black/5 pb-3">
                  <dt className="shrink-0 text-sm text-muted">{c.label}</dt>
                  <dd className="text-right text-sm"><Cell col={c} row={selected} /></dd>
                </div>
              ))}
              <div className="flex items-start justify-between gap-4 pb-1">
                <dt className="shrink-0 text-sm text-muted">ID</dt>
                <dd className="text-right font-mono text-xs text-muted">{selected.id}</dd>
              </div>
            </dl>

            {config.actions.length > 0 && (
              <div className="mt-6">
                <div className="mb-2 text-xs font-semibold text-muted">操作</div>
                <div className="flex flex-wrap gap-2">
                  {config.actions.map((a) => (
                    <button
                      key={a.label}
                      disabled={busy}
                      onClick={() => applyAction(selected, a)}
                      className={`rounded-lg px-4 py-2 text-sm font-semibold text-white transition disabled:opacity-50 ${
                        a.tone === "danger" ? "bg-red-500 hover:brightness-110" : a.tone === "warn" ? "bg-highlight hover:brightness-110" : "bg-mint hover:brightness-110"
                      }`}
                    >
                      {a.label}
                    </button>
                  ))}
                </div>
                <p className="mt-3 text-[11px] text-muted">
                  {busy ? "正在提交操作…" : "操作需确认后生效；配置真实后端时写入 Express/SQLite，未连接时回退本地演示存储。"}
                </p>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}

function resourceType(slug: string): string {
  if (slug === "users") return "user";
  if (slug === "content" || slug === "content-review") return "post";
  if (slug === "reports" || slug === "report-handling") return "report";
  if (slug === "devices") return "device";
  if (slug === "venues") return "venue";
  if (slug === "datasets") return "dataset";
  if (slug === "recordings") return "recording";
  if (slug === "highlights") return "highlight";
  if (slug === "arena-posts") return "arena_post";
  if (slug === "membership") return "membership";
  if (slug === "storage") return "storage_asset";
  if (slug === "release-check") return "release_check";
  if (slug === "system-settings") return "system_setting";
  if (slug === "training") return "training_job";
  if (slug === "models") return "model";
  return slug;
}
