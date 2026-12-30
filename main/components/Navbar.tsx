"use client";

import { useEffect, useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { ArrowRight, Menu, X } from "lucide-react";
import { navItems } from "@/lib/constants";
import { springLayout, springPill, springPress } from "@/lib/motion";

export default function Navbar() {
  const [scrolled, setScrolled] = useState(false);
  const [open, setOpen] = useState(false);
  const [hovered, setHovered] = useState<string | null>(null);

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
      className={`fixed inset-x-0 top-0 z-50 transition-[background-color,color] duration-500 [transition-timing-function:var(--ease-apple)] ${
        scrolled
          ? "liquid-glass-light border-b border-black/[0.06] bg-white/[0.72] text-ink"
          : "liquid-glass border-b border-white/[0.10] bg-night/[0.30] text-white"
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

        <div
          className="hidden items-center gap-1 lg:flex"
          onMouseLeave={() => setHovered(null)}
        >
          {navItems.map((item) => (
            <a
              key={item.href}
              href={item.href}
              onMouseEnter={() => setHovered(item.href)}
              className={`relative rounded-full px-3.5 py-2 text-sm font-medium transition-colors duration-300 ${
                scrolled ? "text-ink/62 hover:text-ink" : "text-white/62 hover:text-white"
              }`}
            >
              {hovered === item.href ? (
                <motion.span
                  layoutId="nav-pill"
                  transition={springPill}
                  className={`absolute inset-0 rounded-full ${
                    scrolled ? "bg-black/[0.06]" : "bg-white/[0.14]"
                  }`}
                />
              ) : null}
              <span className="relative z-10">{item.label}</span>
            </a>
          ))}
        </div>

        <div className="hidden items-center gap-3 lg:flex">
          <motion.a
            href="#mini-program"
            whileHover={{ scale: 1.03 }}
            whileTap={{ scale: 0.97 }}
            transition={springPress}
            className={`group inline-flex items-center gap-2 rounded-full px-5 py-2.5 text-sm font-semibold transition-colors duration-300 ${scrolled ? "bg-night text-white hover:bg-sport" : "bg-white text-night hover:bg-mint"}`}
          >
            了解小程序内测
            <ArrowRight className="size-4 transition-transform duration-300 [transition-timing-function:var(--ease-apple)] group-hover:translate-x-0.5" />
          </motion.a>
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

      <AnimatePresence>
      {open ? (
        <motion.div
          key="mobile-menu"
          initial={{ opacity: 0, height: 0 }}
          animate={{ opacity: 1, height: "auto" }}
          exit={{ opacity: 0, height: 0 }}
          transition={springLayout}
          className="overflow-hidden lg:hidden"
        >
          <div className="liquid-glass min-h-[calc(100vh-64px)] border-t border-white/10 bg-night/[0.92] px-5 py-6 text-white">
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
        </motion.div>
      ) : null}
      </AnimatePresence>
    </header>
  );
}
