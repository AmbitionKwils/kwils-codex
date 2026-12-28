"use client";

import { FormEvent, useEffect, useState } from "react";
import { ArrowRight, CircleDot, LoaderCircle, LockKeyhole, ShieldCheck } from "lucide-react";

type AccessState = "checking" | "locked" | "submitting";

export default function BetaAccessGate() {
  const [account, setAccount] = useState("");
  const [password, setPassword] = useState("");
  const [accessState, setAccessState] = useState<AccessState>("checking");
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;

    fetch("/api/beta-access/status", {
      credentials: "same-origin",
      headers: { Accept: "application/json" }
    })
      .then((response) => response.json())
      .then((result) => {
        if (!active) return;
        if (result.authenticated) {
          window.location.replace("/preview");
          return;
        }
        setAccessState("locked");
      })
      .catch(() => {
        if (active) setAccessState("locked");
      });

    return () => {
      active = false;
    };
  }, []);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError("");
    setAccessState("submitting");

    try {
      const response = await fetch("/api/beta-access/login", {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ account, password })
      });
      const result = await response.json();

      if (!response.ok || !result.success) {
        setError(result.errors?.[0] || "验证失败，请稍后重试。");
        setAccessState("locked");
        return;
      }

      window.location.assign("/preview");
    } catch {
      setError("连接暂时不可用，请稍后重试。");
      setAccessState("locked");
    }
  }

  return (
    <main className="relative grid min-h-[100svh] overflow-hidden bg-night text-white">
      <div className="absolute inset-0 bg-[radial-gradient(circle_at_78%_18%,rgba(32,227,178,.14),transparent_24%),radial-gradient(circle_at_16%_76%,rgba(22,119,255,.12),transparent_28%),linear-gradient(135deg,#080a0f,#101723_58%,#080a0f)]" />
      <div className="mock-court absolute inset-0 opacity-35" aria-hidden="true" />
      <div className="absolute inset-x-0 top-0 h-px bg-gradient-to-r from-transparent via-mint/80 to-transparent" />
      <div className="absolute left-[7%] top-[14%] h-px w-[36%] rotate-[-14deg] bg-gradient-to-r from-transparent via-mint/60 to-transparent" />

      <section className="section-container relative z-10 grid min-h-[100svh] items-center gap-12 py-20 lg:grid-cols-[1fr_460px]">
        <div className="max-w-3xl">
          <div className="inline-flex items-center gap-2 rounded-full border border-mint/24 bg-mint/10 px-4 py-2 text-xs font-semibold uppercase tracking-[0.2em] text-mint">
            <CircleDot className="size-3.5" />
            Private Beta Access
          </div>
          <h1 className="mt-8 text-balance text-5xl font-semibold leading-[0.98] tracking-[-0.055em] sm:text-7xl">
            内测阶段，
            <span className="block text-white/44">暂时无法进入。</span>
          </h1>
          <p className="mt-7 max-w-2xl text-lg leading-8 text-white/58">
            Kwils 正在进行小范围产品校验。官网预览、录像能力和合作入口仅向已授权测试账号开放。
          </p>
          <div className="mt-10 flex flex-wrap gap-3 text-sm font-semibold text-white/54">
            {["AI 高光内测", "球场录像体验", "早期合作预览"].map((label) => (
              <span key={label} className="rounded-full border border-white/10 bg-white/[0.05] px-4 py-2">
                {label}
              </span>
            ))}
          </div>
        </div>

        <div className="rounded-[34px] border border-white/12 bg-white/[0.07] p-6 shadow-[0_30px_100px_rgba(0,0,0,.42)] backdrop-blur-2xl sm:p-8">
          <div className="flex items-start justify-between gap-6">
            <div>
              <p className="text-sm font-semibold uppercase tracking-[0.18em] text-mint">Authorized Entry</p>
              <h2 className="mt-3 text-2xl font-semibold">输入内测门禁账号</h2>
            </div>
            <span className="grid size-12 shrink-0 place-items-center rounded-2xl border border-white/10 bg-white/[0.08] text-mint">
              <LockKeyhole className="size-5" />
            </span>
          </div>

          <form className="mt-8 space-y-4" onSubmit={handleSubmit}>
            <label className="block">
              <span className="mb-2 block text-sm font-semibold text-white/58">门禁账号</span>
              <input
                value={account}
                onChange={(event) => setAccount(event.target.value)}
                autoComplete="username"
                inputMode="numeric"
                required
                className="w-full rounded-2xl border border-white/12 bg-night/58 px-4 py-3.5 text-base text-white outline-none transition placeholder:text-white/24 focus:border-mint/62 focus:ring-4 focus:ring-mint/10"
                placeholder="请输入授权账号"
              />
            </label>
            <label className="block">
              <span className="mb-2 block text-sm font-semibold text-white/58">访问密码</span>
              <input
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                type="password"
                autoComplete="current-password"
                required
                className="w-full rounded-2xl border border-white/12 bg-night/58 px-4 py-3.5 text-base text-white outline-none transition placeholder:text-white/24 focus:border-mint/62 focus:ring-4 focus:ring-mint/10"
                placeholder="请输入访问密码"
              />
            </label>

            {error ? (
              <p role="alert" className="rounded-2xl border border-highlight/24 bg-highlight/10 px-4 py-3 text-sm text-white/76">
                {error}
              </p>
            ) : null}

            <button
              type="submit"
              disabled={accessState !== "locked"}
              className="group inline-flex w-full items-center justify-center gap-2 rounded-2xl bg-mint px-5 py-3.5 text-base font-semibold text-night transition hover:bg-white disabled:cursor-wait disabled:opacity-70"
            >
              {accessState === "checking" || accessState === "submitting" ? (
                <LoaderCircle className="size-4 animate-spin" />
              ) : (
                <ShieldCheck className="size-4" />
              )}
              {accessState === "checking" ? "检查授权状态" : accessState === "submitting" ? "正在验证" : "验证并进入内测"}
              {accessState === "locked" ? <ArrowRight className="size-4 transition group-hover:translate-x-0.5" /> : null}
            </button>
          </form>

          <p className="mt-5 text-xs leading-5 text-white/36">
            未经授权的访问请求会被服务器拒绝并记录。当前页面不提供公开注册入口。
          </p>
        </div>
      </section>
    </main>
  );
}
