import { NextResponse, type NextRequest } from "next/server";
import { verifyJWT } from "@/lib/admin/jwt";

// 仅拦截后台路由,营销站完全不受影响。
export const config = {
  matcher: ["/admin", "/admin/:path*"],
};

const SESSION_COOKIE = "kwils_admin_session";
const isProduction = process.env.NODE_ENV === "production";
const ADMIN_SECRET =
  process.env.ADMIN_JWT_SECRET || (isProduction ? "" : "kwils-dev-admin-secret-change-in-prod");

export async function proxy(req: NextRequest) {
  const { pathname } = req.nextUrl;

  // 不拦截后台自身的鉴权 API(登录/登出/me)
  if (pathname.startsWith("/admin/api")) return NextResponse.next();

  const token = req.cookies.get(SESSION_COOKIE)?.value;
  const session = token && ADMIN_SECRET ? await verifyJWT(token, ADMIN_SECRET) : null;

  // 登录页:已登录则直接进 dashboard,否则放行
  if (pathname === "/admin/login") {
    if (session) {
      return NextResponse.redirect(new URL("/admin/dashboard", req.url));
    }
    return NextResponse.next();
  }

  // /admin 裸路径 → dashboard(再由下方逻辑校验登录)
  if (pathname === "/admin") {
    return NextResponse.redirect(new URL("/admin/dashboard", req.url));
  }

  // 其余后台页面:未登录 → 跳登录页并带上 next
  if (!session) {
    const url = new URL("/admin/login", req.url);
    url.searchParams.set("next", pathname);
    return NextResponse.redirect(url);
  }

  return NextResponse.next();
}
