import { getSession } from "@/lib/admin/session";

// 浏览器 EventSource 不能带自定义头,这里做同源代理:校验管理员登录 → 用 x-admin-token
// 连接 Node 的 /admin/media/events,并把 SSE 流原样透传给浏览器。token 永不进入浏览器。
export const dynamic = "force-dynamic";

const BASE = (process.env.KWILS_API_BASE_URL || process.env.KWILS_NODE_API_BASE || "").trim().replace(/\/$/, "");
const TOKEN = process.env.KWILS_ADMIN_INTERNAL_TOKEN?.trim();

export async function GET() {
  const session = await getSession();
  if (!session) return new Response("未登录", { status: 401 });
  if (!BASE || !TOKEN) {
    // 未连接真实后端:明确告知(不假装实时),客户端据此显示"未连接实时事件流"。
    return new Response("未连接真实媒体后端", { status: 503 });
  }

  let upstream: Response;
  try {
    upstream = await fetch(`${BASE}/admin/media/events`, {
      headers: { "x-admin-token": TOKEN, Accept: "text/event-stream" },
      cache: "no-store",
    });
  } catch {
    return new Response("无法连接媒体后端", { status: 502 });
  }
  if (!upstream.ok || !upstream.body) {
    return new Response("媒体后端事件流不可用", { status: upstream.status || 502 });
  }

  return new Response(upstream.body, {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-transform",
      Connection: "keep-alive",
    },
  });
}
