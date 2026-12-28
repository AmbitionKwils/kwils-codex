import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { verifyJWT } from "./jwt";
import type { Role } from "./nav";

export const SESSION_COOKIE = "kwils_admin_session";
export const SESSION_TTL = 60 * 60 * 8; // 8 小时

const isProduction = process.env.NODE_ENV === "production";

// 生产环境缺少密钥时保持空值并拒绝会话,不再使用公开开发密钥。
export const ADMIN_SECRET =
  process.env.ADMIN_JWT_SECRET || (isProduction ? "" : "kwils-dev-admin-secret-change-in-prod");

export interface AdminSession {
  email: string;
  name: string;
  role: Role;
}

export async function getSession(): Promise<AdminSession | null> {
  if (!ADMIN_SECRET) return null;
  const token = (await cookies()).get(SESSION_COOKIE)?.value;
  if (!token) return null;
  const claims = await verifyJWT(token, ADMIN_SECRET);
  if (!claims) return null;
  return { email: claims.sub, name: claims.name, role: claims.role as Role };
}

/** 未登录 → 跳 /admin/login */
export async function requireSession(): Promise<AdminSession> {
  const session = await getSession();
  if (!session) redirect("/admin/login");
  return session;
}

/** 已登录但无该页权限 → 跳 /admin/dashboard;super_admin 永远放行 */
export async function requireRoles(allowed: Role[]): Promise<AdminSession> {
  const session = await requireSession();
  if (session.role !== "super_admin" && !allowed.includes(session.role)) {
    redirect("/admin/dashboard");
  }
  return session;
}
