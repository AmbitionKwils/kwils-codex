"use client";

import { motion } from "framer-motion";
import { ArrowRight, ScanLine, Sparkles } from "lucide-react";
import { heroTags } from "@/lib/constants";
import HeroVideoBackdrop from "./HeroVideoBackdrop";

export default function Hero() {
  return (
    <section id="top" className="relative min-h-[100svh] overflow-hidden bg-night text-white">
      <HeroVideoBackdrop />

      <div className="section-container relative z-10 flex min-h-[100svh] flex-col justify-center pb-24 pt-32">
        <div className="max-w-4xl">
          <motion.p
            initial={{ opacity: 0, y: 18 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.62, ease: "easeOut" }}
            className="mb-6 text-xs font-semibold uppercase tracking-[0.34em] text-mint md:text-sm"
          >
            Kwils / AI Badminton Image System
          </motion.p>
          <motion.h1
            initial={{ opacity: 0, y: 34 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.76, ease: "easeOut" }}
            className="text-balance text-6xl font-semibold leading-[0.96] tracking-[-0.065em] text-white md:text-8xl xl:text-[112px]"
          >
            让每一拍，
            <span className="block text-white/52">留下高光。</span>
          </motion.h1>
          <motion.p
            initial={{ opacity: 0, y: 24 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.72, delay: 0.1, ease: "easeOut" }}
            className="mt-7 max-w-2xl text-pretty text-lg leading-8 text-white/68 md:text-2xl md:leading-10"
          >
            Kwils 为羽毛球玩家记录训练与比赛，在内测阶段逐步探索 AI 高光剪辑、云端整理和球友分享。
          </motion.p>

          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.68, delay: 0.18, ease: "easeOut" }}
            className="mt-9 flex flex-col gap-3 sm:flex-row"
          >
            <a
              href="#mini-program"
              className="group inline-flex items-center justify-center gap-2 rounded-full bg-white px-6 py-3.5 text-base font-semibold text-night shadow-[0_18px_42px_rgba(0,0,0,.26)] transition hover:bg-mint active:scale-[0.98]"
            >
              了解小程序内测
              <ArrowRight className="size-4 transition group-hover:translate-x-0.5" />
            </a>
            <a
              href="#brand-film"
              className="inline-flex items-center justify-center rounded-full border border-white/[0.18] bg-white/[0.08] px-6 py-3.5 text-base font-semibold text-white backdrop-blur-xl transition hover:bg-white/[0.14] active:scale-[0.98]"
            >
              观看品牌短片
            </a>
          </motion.div>

          <motion.div
            initial={{ opacity: 0, y: 18 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.66, delay: 0.26, ease: "easeOut" }}
            className="mt-10 flex flex-wrap gap-x-5 gap-y-3 text-sm font-medium text-white/56"
          >
            {heroTags.map((tag) => (
              <span key={tag} className="inline-flex items-center gap-2">
                <span className="size-1.5 rounded-full bg-mint shadow-[0_0_16px_rgba(32,227,178,.9)]" />
                {tag}
              </span>
            ))}
          </motion.div>
        </div>

        <motion.div
          initial={{ opacity: 0, y: 24 }}
          animate={{ opacity: 1, y: 0 }}
          transition={{ duration: 0.72, delay: 0.32, ease: "easeOut" }}
          className="absolute bottom-6 right-0 hidden w-[330px] rounded-[26px] border border-white/12 bg-night/46 p-4 shadow-[0_24px_90px_rgba(0,0,0,.36)] backdrop-blur-2xl md:block"
        >
          <div className="flex items-center justify-between">
            <span className="inline-flex items-center gap-2 text-sm font-semibold text-white">
              <ScanLine className="size-4 text-mint" />
              AI Highlight
            </span>
            <span className="rounded-full bg-mint/14 px-2.5 py-1 text-xs font-semibold text-mint">Beta</span>
          </div>
          <div className="mt-5 grid grid-cols-5 gap-2">
            {Array.from({ length: 5 }).map((_, index) => (
              <span
                key={index}
                className={`h-10 rounded-lg ${index === 2 ? "bg-mint/72" : "bg-white/12"}`}
                aria-hidden="true"
              />
            ))}
          </div>
          <div className="mt-4 flex items-center justify-between text-xs font-semibold text-white/46">
            <span>Rally moments detected</span>
            <Sparkles className="size-4 text-mint" />
          </div>
        </motion.div>
      </div>
    </section>
  );
}
