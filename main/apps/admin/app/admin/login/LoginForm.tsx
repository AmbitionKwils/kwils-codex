"use client";

import { useState } from "react";
import { ROLE_LABELS } from "@/lib/admin/nav";
import type { Role } from "@/lib/admin/nav";

type DevAccountOption = {
  email: string;
  role: Role;
};

export default function LoginForm({
  next,
  devAccounts,
}: {
  next: string;
  devAccounts: DevAccountOption[];
}) {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [showAccounts, setShowAccounts] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const res = await fetch("/api/admin/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password }),
      });
      if (!res.ok) {
        const data = await res.json().catch(() => ({}));
        setError(data.error || "登录失败");
        setLoading(false);
        return;
      }
      // 全量跳转,确保服务端布局读到新 cookie
      window.location.href = next || "/admin/dashboard";
    } catch {
      setError("网络错误,请重试");
      setLoading(false);
    }
  }

  return (
    <div className="w-full max-w-[400px]">
      <div className="rounded-3xl border border-white/10 bg-white/[0.06] p-8 shadow-glass backdrop-blur-xl">
        <div className="mb-7">
          <div className="flex items-center gap-2">
            <span className="text-2xl font-black tracking-tight text-white">Kwils</span>
            <span className="rounded-full bg-sport px-2 py-0.5 text-[11px] font-bold text-white">
              ADMIN
            </span>
          </div>
          <h1 className="mt-3 text-xl font-bold text-white">管理后台登录</h1>
          <p className="mt-1 text-sm text-white/50">
            仅限管理员、运营、AI、场馆、审核角色
          </p>
        </div>

        <form onSubmit={submit} className="space-y-4">
          <div>
            <label className="mb-1.5 block text-xs font-semibold text-white/60">
              邮箱
            </label>
            <input
              type="email"
              autoComplete="username"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="admin@kwils.com"
              required
              className="w-full rounded-xl border border-white/10 bg-black/20 px-4 py-3 text-sm text-white placeholder:text-white/30 outline-none transition focus:border-sport focus:ring-2 focus:ring-sport/40"
            />
          </div>
          <div>
            <label className="mb-1.5 block text-xs font-semibold text-white/60">
              密码
            </label>
            <input
              type="password"
              autoComplete="current-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="••••••••"
              required
              className="w-full rounded-xl border border-white/10 bg-black/20 px-4 py-3 text-sm text-white placeholder:text-white/30 outline-none transition focus:border-sport focus:ring-2 focus:ring-sport/40"
            />
          </div>

          {error && (
            <div className="rounded-xl border border-red-500/30 bg-red-500/10 px-4 py-2.5 text-sm text-red-300">
              {error}
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="w-full rounded-xl bg-gradient-to-r from-sport to-[#3D8BFF] py-3 text-sm font-bold text-white shadow-lg shadow-sport/30 transition hover:brightness-110 disabled:opacity-60"
          >
            {loading ? "登录中…" : "登 录"}
          </button>
        </form>

        {devAccounts.length > 0 && (
          <>
            <button
              onClick={() => setShowAccounts((v) => !v)}
              className="mt-6 flex w-full items-center justify-between text-xs text-white/40 transition hover:text-white/70"
            >
              <span>开发测试账号</span>
              <span>{showAccounts ? "收起 ▲" : "展开 ▼"}</span>
            </button>
            {showAccounts && (
              <div className="mt-3 space-y-1.5">
                {devAccounts.map((account) => (
                  <button
                    key={account.email}
                    onClick={() => setEmail(account.email)}
                    className="flex w-full items-center justify-between rounded-lg border border-white/5 bg-black/20 px-3 py-2 text-left text-[11px] transition hover:border-sport/40"
                  >
                    <span className="font-mono text-white/70">{account.email}</span>
                    <span className="rounded-full bg-white/10 px-2 py-0.5 text-white/60">
                      {ROLE_LABELS[account.role]}
                    </span>
                  </button>
                ))}
                <p className="pt-1 text-[10px] leading-relaxed text-white/30">
                  仅填充本地测试邮箱;密码由开发环境测试脚本提供。
                </p>
              </div>
            )}
          </>
        )}
      </div>
      <p className="mt-5 text-center text-[11px] text-white/30">
        © Kwils · 让球场更聪明
      </p>
    </div>
  );
}
