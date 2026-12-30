"use client";

import { useEffect, useState } from "react";
import { motion } from "framer-motion";
import NumberFlow from "@number-flow/react";
import { ArrowRight, ScanLine, Sparkles } from "lucide-react";
import { heroTags } from "@/lib/constants";
import { appleEaseSoft, springPress } from "@/lib/motion";
import HeroVideoBackdrop from "./HeroVideoBackdrop";

/** 标题逐字入场（React Bits 式）：每字带模糊与上浮，弹簧式错峰。 */
function SplitLine({ text, delay = 0, className = "" }: { text: string; delay?: number; className?: string }) {
  return (
    <span className={`block ${className}`} aria-hidden="true">
      {Array.from(text).map((char, index) => (
        <motion.span
          key={`${char}-${index}`}
          initial={{ opacity: 0, y: "0.45em", filter: "blur(8px)" }}
          animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
          transition={{ duration: 0.72, delay: delay + index * 0.055, ease: appleEaseSoft }}
          className="inline-block"
        >
          {char}
        </motion.span>
      ))}
    </span>
  );
}

export default function Hero() {
  // 示意比分：入场后逐位滚动到 21 : 18（NumberFlow），非真实比赛数据。
  const [score, setScore] = useState<[number, number]>([0, 0]);
  useEffect(() => {
    const timer = window.setTimeout(() => setScore([21, 18]), 650);
    return () => window.clearTimeout(timer);
  }, []);

  return (
    <section id="top" className="relative min-h-[100svh] overflow-hidden bg-night text-white">
      <HeroVideoBackdrop />

      <div className="section-container relative z-10 flex min-h-[100svh] flex-col justify-center pb-24 pt-32">
        <div className="max-w-4xl">
          <motion.p
            initial={{ opacity: 0, y: 18 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.66, ease: appleEaseSoft }}
            className="mb-6 text-xs font-semibold uppercase tracking-[0.34em] text-mint md:text-sm"
          >
            Kwils / AI Badminton Image System
          </motion.p>
          <h1
            aria-label="让每一拍，留下高光。"
            className="text-balance text-6xl font-semibold leading-[0.96] tracking-[-0.065em] text-white md:text-8xl xl:text-[112px]"
          >
            <SplitLine text="让每一拍，" delay={0.08} />
            <SplitLine text="留下高光。" delay={0.34} className="text-white/52" />
          </h1>
          <motion.p
            initial={{ opacity: 0, y: 24 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.72, delay: 0.42, ease: appleEaseSoft }}
            className="mt-7 max-w-2xl text-pretty text-lg leading-8 text-white/68 md:text-2xl md:leading-10"
          >
            Kwils 为羽毛球玩家记录训练与比赛，在内测阶段逐步探索 AI 高光剪辑、云端整理和球友分享。
          </motion.p>

          <motion.div
            initial={{ opacity: 0, y: 20 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.68, delay: 0.52, ease: appleEaseSoft }}
            className="mt-9 flex flex-col gap-3 sm:flex-row"
          >
            <motion.a
              href="#mini-program"
              whileHover={{ scale: 1.03 }}
              whileTap={{ scale: 0.97 }}
              transition={springPress}
              className="group inline-flex items-center justify-center gap-2 rounded-full bg-white px-6 py-3.5 text-base font-semibold text-night shadow-[0_18px_42px_rgba(0,0,0,.26)] transition-colors duration-300 hover:bg-mint"
            >
              了解小程序内测
              <ArrowRight className="size-4 transition-transform duration-300 [transition-timing-function:var(--ease-apple)] group-hover:translate-x-0.5" />
            </motion.a>
            <motion.a
              href="#brand-film"
              whileHover={{ scale: 1.03 }}
              whileTap={{ scale: 0.97 }}
              transition={springPress}
              className="liquid-glass inline-flex items-center justify-center rounded-full border border-white/[0.18] bg-white/[0.08] px-6 py-3.5 text-base font-semibold text-white transition-colors duration-300 hover:bg-white/[0.14]"
            >
              观看品牌短片
            </motion.a>
          </motion.div>

          <motion.div
            initial={{ opacity: 0, y: 18 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.66, delay: 0.6, ease: appleEaseSoft }}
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
          transition={{ duration: 0.72, delay: 0.66, ease: appleEaseSoft }}
          className="liquid-glass absolute bottom-6 right-0 hidden w-[330px] rounded-[26px] border border-white/12 bg-night/40 p-4 md:block"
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
          <div className="mt-4 flex items-end justify-between">
            <div>
              <div className="number-flow-tabular text-3xl font-semibold leading-none text-white">
                <NumberFlow value={score[0]} />
                <span className="mx-1.5 text-white/36">:</span>
                <NumberFlow value={score[1]} />
              </div>
              <p className="mt-1.5 text-xs font-semibold text-white/46">示意比分 · Rally moments detected</p>
            </div>
            <Sparkles className="size-4 text-mint" />
          </div>
        </motion.div>
      </div>
    </section>
  );
}
