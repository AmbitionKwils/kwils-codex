"use client";

import { motion } from "framer-motion";
import { Cloud, Play, Share2 } from "lucide-react";

const statementCards = [
  {
    icon: Play,
    title: "Capture",
    text: "一场训练、一局双打、一次关键回合，都先被稳定记录下来。"
  },
  {
    icon: Cloud,
    title: "Library",
    text: "录像和高光进入云端档案，形成持续可回看的运动影像。"
  },
  {
    icon: Share2,
    title: "Highlight",
    text: "精彩片段被整理成适合复盘、发布和分享的内容。"
  }
];

export default function ProductStatement() {
  return (
    <section id="product" className="bg-white">
      <div className="section-container py-24 md:py-36">
        <motion.div
          initial={{ opacity: 0, y: 28 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-90px" }}
          transition={{ duration: 0.75, ease: "easeOut" }}
          className="mx-auto max-w-5xl text-center"
        >
          <h2 className="text-balance text-5xl font-semibold leading-[1.04] text-ink md:text-7xl">
            每一场球，都值得被记录。
          </h2>
          <p className="mx-auto mt-7 max-w-3xl text-pretty text-xl leading-9 text-muted md:text-2xl md:leading-10">
            从普通录像到 AI 高光，Kwils 帮你把球场上的精彩瞬间留下来。
          </p>
        </motion.div>

        <div className="mx-auto mt-16 grid max-w-6xl gap-5 md:grid-cols-3">
          {statementCards.map((card, index) => {
            const Icon = card.icon;
            return (
              <motion.article
                key={card.title}
                initial={{ opacity: 0, y: 26 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true, margin: "-80px" }}
                transition={{ duration: 0.58, delay: index * 0.08, ease: "easeOut" }}
                whileHover={{ y: -6 }}
                className="group min-h-[220px] rounded-[32px] border border-black/[0.06] bg-[#f5f5f7] p-6 transition hover:bg-white hover:shadow-lift"
              >
                <div className="flex items-center justify-between">
                  <span className="grid size-12 place-items-center rounded-2xl bg-white text-sport shadow-[inset_0_0_0_1px_rgba(0,0,0,.04)] transition group-hover:bg-night group-hover:text-mint">
                    <Icon className="size-5" />
                  </span>
                  <span className="text-xs font-semibold uppercase tracking-[0.18em] text-muted">
                    0{index + 1}
                  </span>
                </div>
                <h3 className="mt-8 text-2xl font-semibold text-ink">{card.title}</h3>
                <p className="mt-3 text-base leading-7 text-muted">{card.text}</p>
              </motion.article>
            );
          })}
        </div>
      </div>
    </section>
  );
}
