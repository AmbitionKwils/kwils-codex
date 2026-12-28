import { NextResponse, type NextRequest } from "next/server";
import { getSession } from "@/lib/admin/session";
import { findNav, canAccess } from "@/lib/admin/nav";
import { getResource } from "@/lib/admin/data/resources";
import { listRows, patchRow } from "@/lib/admin/store";

async function guard(slug: string) {
  const session = await getSession();
  if (!session) {
    return { res: NextResponse.json({ error: "未登录" }, { status: 401 }) };
  }
  const item = findNav(slug);
  if (!item) return { res: NextResponse.json({ error: "未找到" }, { status: 404 }) };
  if (!canAccess(session.role, item)) {
    return { res: NextResponse.json({ error: "无权限" }, { status: 403 }) };
  }
  return { session, item };
}

export async function GET(
  _req: NextRequest,
  { params }: { params: Promise<{ slug: string }> }
) {
  const { slug } = await params;
  const g = await guard(slug);
  if ("res" in g) return g.res;

  const cfg = getResource(slug);
  if (!cfg) return NextResponse.json({ error: "无该资源" }, { status: 404 });
  const live = await fetchBackendResource(slug);

  return NextResponse.json({
    meta: { title: g.item.label, desc: g.item.desc, group: g.item.group },
    config: {
      columns: cfg.columns,
      filters: cfg.filters,
      statusKey: cfg.statusKey ?? null,
      actions: cfg.actions ?? [],
    },
    rows: live?.rows ?? listRows(slug),
    source: live ? "backend" : "mock",
  });
}

export async function PATCH(
  req: NextRequest,
  { params }: { params: Promise<{ slug: string }> }
) {
  const { slug } = await params;
  const g = await guard(slug);
  if ("res" in g) return g.res;

  let id = "";
  let patch: Record<string, unknown> = {};
  try {
    const body = await req.json();
    id = typeof body.id === "string" ? body.id : "";
    patch = body.patch && typeof body.patch === "object" ? body.patch : {};
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }

  const live = await patchBackendResource(slug, id, patch);
  if (live?.row) return NextResponse.json({ row: live.row, source: "backend" });
  if (live?.error) return NextResponse.json({ error: live.error }, { status: 502 });

  const updated = patchRow(slug, id, patch);
  if (!updated) return NextResponse.json({ error: "未找到记录" }, { status: 404 });
  return NextResponse.json({ row: updated, source: "mock" });
}

function backendBaseURL(): string {
  return (process.env.KWILS_API_BASE_URL || "").trim().replace(/\/$/, "");
}

async function fetchBackendResource(slug: string): Promise<{ rows: unknown[] } | null> {
  const base = backendBaseURL();
  if (!base) return null;
  try {
    const res = await fetch(`${base}/admin/resources/${encodeURIComponent(slug)}`, {
      cache: "no-store",
      headers: backendHeaders(),
    });
    if (!res.ok) return null;
    const body = await res.json() as { data?: { rows?: unknown[] } };
    return Array.isArray(body.data?.rows) ? { rows: body.data.rows } : null;
  } catch {
    return null;
  }
}

async function patchBackendResource(
  slug: string,
  id: string,
  patch: Record<string, unknown>
): Promise<{ row: unknown; error?: never } | { row?: never; error: string } | null> {
  const base = backendBaseURL();
  if (!base) return null;
  try {
    const res = await fetch(`${base}/admin/resources/${encodeURIComponent(slug)}/${encodeURIComponent(id)}`, {
      method: "PATCH",
      cache: "no-store",
      headers: backendHeaders({ "Content-Type": "application/json" }),
      body: JSON.stringify({ patch }),
    });
    if (!res.ok) {
      return { error: "真实后端暂时不可用，修改没有写入 App 数据源。" };
    }
    const body = await res.json() as { data?: { row?: unknown } };
    return body.data?.row ? { row: body.data.row } : { error: "真实后端返回格式异常，修改没有写入 App 数据源。" };
  } catch {
    return { error: "无法连接真实后端，修改没有写入 App 数据源。" };
  }
}

function backendHeaders(extra?: HeadersInit): HeadersInit {
  const token = process.env.KWILS_ADMIN_INTERNAL_TOKEN?.trim();
  return {
    Accept: "application/json",
    ...(token ? { "x-admin-token": token } : {}),
    ...extra,
  };
}
