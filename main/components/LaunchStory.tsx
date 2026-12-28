"use client";

import { motion } from "framer-motion";
import { ArrowUpRight, ScanLine, Sparkles, TimerReset } from "lucide-react";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";

const storyCards = [
  {
    eyebrow: "Motion",
    title: "速度，不应该只留在记忆里。",
    subtitle: "训练中的启动、扑网和防守转换，都值得被完整保留。",
    src: media.launchMotion,
    icon: TimerReset
  },
  {
    eyebrow: "Precision",
    title: "每一个关键回合，都有被发现的价值。",
    subtitle: "AI 高光能力正在内测，目标是让长视频更快变成可回看的片段。",
    src: media.launchPrecision,
    icon: ScanLine
  }
];

export default function LaunchStory() {
  return (
    <section className="relative overflow-hidden bg-night py-24 text-white md:py-36">
      <div className="absolute inset-0 bg-[radial-gradient(circle_at_22%_14%,rgba(32,227,178,.1),transparent_24%),radial-gradient(circle_at_84%_32%,rgba(22,119,255,.1),transparent_26%)]" />
      <div className="section-container relative z-10">
        <motion.div
          initial={{ opacity: 0, y: 28 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-90px" }}
          transition={{ duration: 0.72, ease: "easeOut" }}
          className="max-w-5xl"
        >
          <p className="text-sm font-semibold uppercase tracking-[0.28em] text-mint">Built For The Rally</p>
          <h2 className="mt-5 text-balance text-5xl font-semibold leading-[1.02] tracking-[-0.045em] md:text-8xl">
            一块球场。
            <span className="block text-white/42">一段真正属于你的影像。</span>
          </h2>
          <p className="mt-7 max-w-3xl text-lg leading-8 text-white/62 md:text-2xl md:leading-10">
            Kwils 把羽毛球的速度、节奏和胜负瞬间，整理成更适合复盘与分享的运动影像体验。
          </p>
        </motion.div>

        <div className="mt-14 grid gap-5 lg:grid-cols-[1.18fr_.82fr]">
          <motion.article
            initial={{ opacity: 0, y: 32 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, margin: "-90px" }}
            transition={{ duration: 0.76, ease: "easeOut" }}
            className="group relative min-h-[660px] overflow-hidden rounded-[36px] border border-white/12 bg-carbon shadow-[0_34px_120px_rgba(0,0,0,.4)]"
          >
            <MediaImage
              src={media.launchTraining}
              alt="球馆内羽毛球训练扣杀"
              className="absolute inset-0"
              imgClassName="object-[56%_center] transition duration-1000 group-hover:scale-[1.035]"
            />
            <div className="absolute inset-0 bg-gradient-to-t from-night via-night/16 to-night/24" />
            <div className="absolute left-5 right-5 top-5 z-20 flex items-center justify-between rounded-full border border-white/12 bg-night/38 px-4 py-2 text-xs font-semibold text-white/72 backdrop-blur-2xl">
              <span className="inline-flex items-center gap-2">
                <span className="size-2 rounded-full bg-mint shadow-[0_0_16px_rgba(32,227,178,.9)]" />
                Court capture
              </span>
              <span>Training night</span>
            </div>
            <div className="absolute bottom-0 left-0 right-0 z-20 p-6 md:p-8">
              <p className="text-sm font-semibold uppercase tracking-[0.2em] text-mint">01 / Capture</p>
              <h3 className="mt-3 max-w-2xl text-4xl font-semibold leading-[1.03] md:text-6xl">
                从上场开始，
                <span className="block text-white/54">把状态留住。</span>
              </h3>
            </div>
          </motion.article>

          <div className="grid gap-5">
            {storyCards.map((card, index) => {
              const Icon = card.icon;
              return (
                <motion.article
                  key={card.eyebrow}
                  initial={{ opacity: 0, y: 26 }}
                  whileInView={{ opacity: 1, y: 0 }}
                  viewport={{ once: true, margin: "-80px" }}
                  transition={{ duration: 0.66, delay: index * 0.08, ease: "easeOut" }}
                  className="group relative min-h-[318px] overflow-hidden rounded-[32px] border border-white/12 bg-carbon"
                >
                  <MediaImage
                    src={card.src}
                    alt={card.title}
                    className="absolute inset-0"
                    imgClassName="object-[54%_center] transition duration-1000 group-hover:scale-[1.045]"
                  />
                  <div className="absolute inset-0 bg-gradient-to-t from-night via-night/36 to-night/16" />
                  <div className="absolute left-5 right-5 top-5 z-20 flex items-center justify-between">
                    <span className="grid size-11 place-items-center rounded-2xl border border-white/12 bg-night/46 text-mint backdrop-blur-xl">
                      <Icon className="size-5" />
                    </span>
                    <ArrowUpRight className="size-5 text-white/62 transition group-hover:-translate-y-0.5 group-hover:translate-x-0.5" />
                  </div>
                  <div className="absolute bottom-0 left-0 right-0 z-20 p-5 md:p-6">
                    <p className="text-xs font-semibold uppercase tracking-[0.2em] text-mint">
                      0{index + 2} / {card.eyebrow}
                    </p>
                    <h3 className="mt-3 max-w-md text-2xl font-semibold leading-tight">{card.title}</h3>
                    <p className="mt-3 max-w-md text-sm leading-6 text-white/58">{card.subtitle}</p>
                  </div>
                </motion.article>
              );
            })}
          </div>
        </div>

        <motion.div
          initial={{ opacity: 0, y: 24 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-80px" }}
          transition={{ duration: 0.66, ease: "easeOut" }}
          className="mt-5 flex flex-col justify-between gap-5 rounded-[30px] border border-white/10 bg-white/[0.06] p-6 backdrop-blur-xl md:flex-row md:items-center"
        >
          <div>
            <p className="inline-flex items-center gap-2 text-sm font-semibold text-mint">
              <Sparkles className="size-4" />
              Staged rollout
            </p>
            <p className="mt-2 max-w-3xl text-lg leading-8 text-white/68">
              AI 高光、云空间和智能设备能力将按内测节奏逐步开放，官网展示产品方向与体验愿景。
            </p>
          </div>
          <a
            href="#beta"
            className="inline-flex shrink-0 items-center justify-center gap-2 rounded-full bg-white px-5 py-3 text-sm font-semibold text-night transition hover:bg-mint active:scale-[0.98]"
          >
            申请加入内测
            <ArrowUpRight className="size-4" />
          </a>
        </motion.div>
      </div>
    </section>
  );
}
