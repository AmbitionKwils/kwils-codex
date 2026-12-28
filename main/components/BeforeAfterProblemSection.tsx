"use client";

import { motion } from "framer-motion";
import { ArrowRight, CheckCircle2, XCircle } from "lucide-react";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";
import SectionTitle from "./SectionTitle";

const beforeItems = ["朋友代拍不稳定", "长视频找不到精彩瞬间", "打完球就结束了"];
const afterItems = ["一键记录", "自动生成高光", "云端保存并分享"];

export default function BeforeAfterProblemSection() {
  return (
    <section className="bg-white section-pad">
      <div className="section-container">
        <div className="grid gap-12 lg:grid-cols-[0.82fr_1.18fr] lg:items-center">
          <SectionTitle
            title="精彩瞬间，总是来得太快。"
            subtitle="羽毛球节奏快、回合短、动作密集。Kwils 用记录、识别和整理，把原本容易流失的瞬间变成可回看、可复盘、可分享的运动影像。"
          />

          <motion.div
            initial={{ opacity: 0, y: 28 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, margin: "-80px" }}
            transition={{ duration: 0.7, ease: "easeOut" }}
            className="overflow-hidden rounded-[36px] border border-black/[0.06] bg-[#f5f5f7] p-4 shadow-lift md:p-5"
          >
            <div className="grid gap-4 md:grid-cols-2">
              <ProblemList title="没有 Kwils" items={beforeItems} tone="before" />
              <ProblemList title="使用 Kwils" items={afterItems} tone="after" />
            </div>

            <div className="mt-4 grid gap-4 lg:grid-cols-[1fr_auto_1fr] lg:items-stretch">
              <MediaImage
                src={media.beforeMatchRaw}
                alt="原始比赛长视频缩略图"
                badge="Before · 12:48"
                className="min-h-[260px] rounded-[28px]"
              >
                <div className="absolute inset-0 bg-gradient-to-t from-night/85 via-night/16 to-transparent" />
                <div className="absolute bottom-4 left-4 right-4 z-20">
                  <p className="text-sm font-semibold text-white">整场长视频</p>
                  <Timeline dense />
                </div>
              </MediaImage>

              <div className="hidden w-12 items-center justify-center lg:flex">
                <span className="grid size-10 place-items-center rounded-full bg-night text-mint">
                  <ArrowRight className="size-4" />
                </span>
              </div>

              <MediaImage
                src={media.afterHighlightFrame}
                alt="AI 高光短片缩略图"
                badge="After · 30s Highlight"
                className="min-h-[260px] rounded-[28px]"
              >
                <div className="absolute inset-0 bg-gradient-to-t from-night/86 via-night/12 to-transparent" />
                <div className="absolute bottom-4 left-4 right-4 z-20">
                  <p className="text-sm font-semibold text-white">AI 已识别 5 个高光片段</p>
                  <Timeline />
                </div>
              </MediaImage>
            </div>
          </motion.div>
        </div>
      </div>
    </section>
  );
}

function ProblemList({
  title,
  items,
  tone
}: {
  title: string;
  items: string[];
  tone: "before" | "after";
}) {
  const after = tone === "after";
  return (
    <div className={`rounded-[26px] p-5 ${after ? "bg-night text-white" : "bg-white text-ink"}`}>
      <p className={`text-sm font-semibold ${after ? "text-mint" : "text-muted"}`}>{title}</p>
      <div className="mt-4 space-y-3">
        {items.map((item) => (
          <div key={item} className="flex items-center gap-3 text-sm font-semibold">
            {after ? (
              <CheckCircle2 className="size-4 shrink-0 text-mint" />
            ) : (
              <XCircle className="size-4 shrink-0 text-highlight" />
            )}
            <span className={after ? "text-white/78" : "text-ink/72"}>{item}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

function Timeline({ dense = false }: { dense?: boolean }) {
  const clips = dense ? [12, 22, 48, 74] : [18, 36, 58, 79];
  return (
    <div className="mt-3 rounded-2xl border border-white/12 bg-white/10 p-3 backdrop-blur-xl">
      <div className="relative h-2 overflow-hidden rounded-full bg-white/14">
        <div className="absolute inset-y-0 left-0 w-full bg-gradient-to-r from-white/10 via-white/22 to-white/10" />
        {clips.map((left, index) => (
          <span
            key={left}
            className={`absolute top-0 h-full rounded-full ${dense ? "w-[7%] bg-white/44" : "w-[10%] bg-mint"}`}
            style={{ left: `${left}%` }}
            aria-hidden="true"
          />
        ))}
      </div>
      <div className="mt-3 grid grid-cols-5 gap-1">
        {Array.from({ length: 5 }).map((_, index) => (
          <span
            key={index}
            className={`h-10 rounded-xl ${dense ? "bg-white/10" : "bg-mint/20"}`}
            aria-hidden="true"
          />
        ))}
      </div>
    </div>
  );
}
