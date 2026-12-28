import { scryptSync, timingSafeEqual } from "node:crypto";
import { NextResponse, type NextRequest } from "next/server";
import { findAccount } from "@/lib/admin/accounts";
import { signJWT } from "@/lib/admin/jwt";
import { SESSION_COOKIE, SESSION_TTL, ADMIN_SECRET } from "@/lib/admin/session";
import type { Role } from "@/lib/admin/nav";

function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function verifyScryptPassword(password: string, encoded: string): boolean {
  const [saltValue, hashValue] = encoded.split(".");
  if (!saltValue || !hashValue) return false;
  try {
    const salt = Buffer.from(saltValue, "base64url");
    const expected = Buffer.from(hashValue, "base64url");
    if (salt.length < 16 || expected.length !== 64) return false;
    const actual = scryptSync(password, salt, expected.length, {
      N: 16384,
      r: 8,
      p: 1,
      maxmem: 64 * 1024 * 1024,
    });
    return timingSafeEqual(actual, expected);
  } catch {
    return false;
  }
}

type LoginAccount = {
  email: string;
  name: string;
  role: Role;
};

function productionAccount(email: string, password: string): {
  configured: boolean;
  account?: LoginAccount;
} {
  const configuredEmail = process.env.ADMIN_LOGIN_EMAIL?.trim().toLowerCase() ?? "";
  const passwordHash = process.env.ADMIN_LOGIN_PASSWORD_HASH?.trim() ?? "";
  if (!configuredEmail || !passwordHash || !ADMIN_SECRET) return { configured: false };

  const emailMatches = safeEqual(configuredEmail, email.trim().toLowerCase());
  const passwordMatches = verifyScryptPassword(password, passwordHash);
  if (!emailMatches || !passwordMatches) return { configured: true };

  return {
    configured: true,
    account: {
      email: configuredEmail,
      name: process.env.ADMIN_LOGIN_NAME?.trim() || "超级管理员",
      role: "super_admin",
    },
  };
}

export async function POST(req: NextRequest) {
  let email = "";
  let password = "";
  try {
    const body = await req.json();
    email = typeof body.email === "string" ? body.email : "";
    password = typeof body.password === "string" ? body.password : "";
  } catch {
    return NextResponse.json({ error: "请求格式错误" }, { status: 400 });
  }

  let account: LoginAccount | undefined;
  if (process.env.NODE_ENV === "production") {
    const production = productionAccount(email, password);
    if (!production.configured) {
      return NextResponse.json({ error: "管理员认证尚未配置" }, { status: 503 });
    }
    account = production.account;
  } else {
    const devAccount = findAccount(email);
    if (devAccount && safeEqual(devAccount.password, password)) {
      account = devAccount;
    }
  }

  if (!account) {
    return NextResponse.json({ error: "邮箱或密码错误" }, { status: 401 });
  }

  const token = await signJWT(
    { sub: account.email, name: account.name, role: account.role },
    ADMIN_SECRET,
    SESSION_TTL
  );

  const res = NextResponse.json({
    user: { email: account.email, name: account.name, role: account.role },
  });
  res.cookies.set(SESSION_COOKIE, token, {
    httpOnly: true,
    sameSite: "lax",
    path: "/",
    maxAge: SESSION_TTL,
    secure: process.env.NODE_ENV === "production",
  });
  return res;
}
