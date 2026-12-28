"use client";

import { motion } from "framer-motion";
import { Cloud, Play, ScanLine, Share2, Sparkles } from "lucide-react";
import { media } from "@/lib/media";
import MediaVideo from "./MediaVideo";
import SectionTitle from "./SectionTitle";

const filmBeats = [
  { icon: Play, label: "记录开场", value: "Match Capture" },
  { icon: ScanLine, label: "AI 识别", value: "Highlight Scan" },
  { icon: Cloud, label: "云端整理", value: "Cloud Library" },
  { icon: Share2, label: "社区分享", value: "Share Moments" }
];

export default function BrandFilm() {
  return (
    <section id="brand-film" className="relative overflow-hidden bg-night py-20 text-white md:py-28">
      <div className="absolute inset-0 opacity-70" aria-hidden="true">
        <div className="absolute inset-x-[-12%] bottom-[-24%] h-[48%] rotate-[-1deg] bg-[linear-gradient(90deg,transparent_7%,rgba(32,227,178,.28)_7.25%,transparent_7.45%,transparent_50%,rgba(255,255,255,.2)_50.2%,transparent_50.42%,transparent_83%,rgba(22,119,255,.22)_83.25%,transparent_83.45%)]" />
        <div className="absolute left-[8%] top-[16%] h-px w-56 rotate-[-18deg] bg-gradient-to-r from-transparent via-mint to-transparent" />
        <div className="absolute right-[10%] top-[28%] h-px w-72 rotate-[-18deg] bg-gradient-to-r from-transparent via-sport to-transparent" />
      </div>

      <div className="section-container relative z-10">
        <div className="grid items-end gap-10 lg:grid-cols-[0.95fr_0.55fr]">
          <SectionTitle
            tone="dark"
            title="把球场节奏，剪成有赛事感的影像。"
            subtitle="从发接发、相持、突击到赛后复盘，Kwils 用录像、AI 识别和云端整理，把每一次上场变成可回看、可传播的运动内容。"
            maxWidth="max-w-4xl"
          />
          <motion.div
            initial={{ opacity: 0, y: 24 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, margin: "-80px" }}
            transition={{ duration: 0.65, ease: "easeOut" }}
            className="lg:justify-self-end"
          >
            <div className="inline-flex items-center gap-2 rounded-full border border-white/12 bg-white/[0.07] px-4 py-2 text-sm font-semibold text-white/72 backdrop-blur-xl">
              <Sparkles className="size-4 text-mint" />
              AI 高光能力内测中
            </div>
            <p className="mt-3 max-w-sm text-sm leading-6 text-white/48">
              让训练局、俱乐部赛和城市球友局，都拥有更接近职业比赛的回放质感。
            </p>
          </motion.div>
        </div>

        <motion.div
          initial={{ opacity: 0, y: 36 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-90px" }}
          transition={{ duration: 0.75, ease: "easeOut" }}
          className="mt-12 grid gap-6 lg:grid-cols-[1fr_280px]"
        >
          <div className="group relative overflow-hidden rounded-[32px] border border-white/[0.12] bg-carbon shadow-[0_40px_120px_rgba(0,0,0,.42)]">
            <div className="absolute inset-0 z-10 pointer-events-none bg-[radial-gradient(circle_at_20%_16%,rgba(32,227,178,.22),transparent_24%),linear-gradient(180deg,transparent_62%,rgba(8,10,15,.72))]" />
            <MediaVideo
              className="aspect-video w-full"
              src={media.brandFilmVideo}
              poster={media.brandFilmPoster}
              title="Kwils 品牌短片"
              overlay={false}
              autoPlay={false}
              muted={false}
              loop={false}
              controls
              preload="metadata"
            />
            <div className="pointer-events-none absolute inset-0 z-10 bg-gradient-to-t from-night/82 via-night/22 to-night/28" />
            <div className="pointer-events-none absolute bottom-5 left-5 right-5 z-20 flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
              <div>
                <p className="text-sm font-semibold uppercase tracking-[0.18em] text-mint">
                  Kwils Brand Film
                </p>
                <p className="mt-2 text-2xl font-semibold text-white md:text-3xl">
                  真实球场，真实回合，真实高光。
                </p>
              </div>
              <div className="inline-flex w-fit items-center gap-2 rounded-full border border-white/12 bg-white/[0.1] px-4 py-2 text-sm font-semibold text-white/76 backdrop-blur-xl">
                <span className="size-2 rounded-full bg-mint shadow-[0_0_18px_rgba(32,227,178,.9)]" />
                Rally review mode
              </div>
            </div>
          </div>

          <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-1">
            {filmBeats.map((beat, index) => {
              const Icon = beat.icon;
              return (
                <motion.div
                  key={beat.label}
                  initial={{ opacity: 0, x: 20 }}
                  whileInView={{ opacity: 1, x: 0 }}
                  viewport={{ once: true, margin: "-60px" }}
                  transition={{ duration: 0.55, delay: index * 0.06, ease: "easeOut" }}
                  className="rounded-3xl border border-white/[0.1] bg-white/[0.06] p-5 backdrop-blur-xl transition hover:-translate-y-1 hover:border-mint/30 hover:bg-white/[0.09]"
                >
                  <div className="flex items-center justify-between gap-4">
                    <div className="grid size-11 place-items-center rounded-2xl bg-mint/12 text-mint">
                      <Icon className="size-5" />
                    </div>
                    <span className="text-sm font-semibold text-white/42">
                      {String(index + 1).padStart(2, "0")}
                    </span>
                  </div>
                  <p className="mt-5 text-lg font-semibold text-white">{beat.label}</p>
                  <p className="mt-1 text-sm font-medium text-white/48">{beat.value}</p>
                </motion.div>
              );
            })}
          </div>
        </motion.div>
      </div>
    </section>
  );
}
