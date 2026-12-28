"use client";

import { useEffect, useState } from "react";
import { ArrowRight, Menu, X } from "lucide-react";
import { navItems } from "@/lib/constants";

export default function Navbar() {
  const [scrolled, setScrolled] = useState(false);
  const [open, setOpen] = useState(false);

  useEffect(() => {
    const update = () => setScrolled(window.scrollY > 12);
    update();
    window.addEventListener("scroll", update, { passive: true });
    return () => window.removeEventListener("scroll", update);
  }, []);

  useEffect(() => {
    document.body.style.overflow = open ? "hidden" : "";
    return () => {
      document.body.style.overflow = "";
    };
  }, [open]);

  const close = () => setOpen(false);

  return (
    <header
      className={`fixed inset-x-0 top-0 z-50 transition-all duration-300 ${
        scrolled
          ? "border-b border-black/[0.08] bg-white/[0.84] text-ink shadow-[0_8px_32px_rgba(0,0,0,.08)] backdrop-blur-2xl"
          : "border-b border-white/[0.08] bg-night/[0.28] text-white backdrop-blur-2xl"
      }`}
    >
      <nav className="section-container flex h-16 items-center justify-between gap-4">
        <a href="#top" className="group flex items-center gap-3" aria-label="Kwils 首页" onClick={close}>
          <span className={`relative grid size-9 place-items-center overflow-hidden rounded-2xl shadow-[0_8px_22px_rgba(17,17,17,.08)] ${scrolled ? "border border-black/[0.06] bg-white text-night" : "border border-white/[0.14] bg-white/[0.12] text-white"}`}>
            <span className="absolute inset-x-2 bottom-2 h-px bg-mint" />
            <span className="text-sm font-black">K</span>
          </span>
          <span className="text-lg font-semibold">Kwils</span>
        </a>

        <div className="hidden items-center gap-6 lg:flex">
          {navItems.map((item) => (
            <a
              key={item.href}
              href={item.href}
              className={`text-sm font-medium transition ${scrolled ? "text-ink/62 hover:text-ink" : "text-white/62 hover:text-white"}`}
            >
              {item.label}
            </a>
          ))}
        </div>

        <div className="hidden items-center gap-3 lg:flex">
          <a
            href="#mini-program"
            className={`group inline-flex items-center gap-2 rounded-full px-5 py-2.5 text-sm font-semibold transition active:scale-[0.98] ${scrolled ? "bg-night text-white hover:bg-sport" : "bg-white text-night hover:bg-mint"}`}
          >
            了解小程序内测
            <ArrowRight className="size-4 transition group-hover:translate-x-0.5" />
          </a>
        </div>

        <button
          type="button"
          aria-label={open ? "关闭菜单" : "打开菜单"}
          aria-expanded={open}
          onClick={() => setOpen((value) => !value)}
          className={`grid size-10 place-items-center rounded-full transition active:scale-95 lg:hidden ${scrolled ? "border border-black/[0.12] bg-black/[0.04] text-ink hover:bg-black/[0.08]" : "border border-white/[0.16] bg-white/[0.08] text-white hover:bg-white/[0.14]"}`}
        >
          {open ? <X className="size-5" /> : <Menu className="size-5" />}
        </button>
      </nav>

      {open ? (
        <div className="lg:hidden">
          <div className="min-h-[calc(100vh-64px)] border-t border-white/10 bg-night/[0.96] px-5 py-6 text-white backdrop-blur-2xl">
            <div className="grid gap-2">
              {navItems.map((item) => (
                <a
                  key={item.href}
                  href={item.href}
                  onClick={close}
                  className="rounded-2xl px-4 py-4 text-lg font-semibold text-white/[0.78] transition hover:bg-white/[0.08] hover:text-white"
                >
                  {item.label}
                </a>
              ))}
            </div>
            <a
              href="#mini-program"
              onClick={close}
              className="mt-6 flex items-center justify-center gap-2 rounded-2xl bg-mint px-5 py-4 text-base font-semibold text-night transition active:scale-[0.98]"
            >
              了解小程序内测
              <ArrowRight className="size-4" />
            </a>
          </div>
        </div>
      ) : null}
    </header>
  );
}
