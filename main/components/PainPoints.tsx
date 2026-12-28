"use client";

import { motion } from "framer-motion";
import { Clock3, Scissors, Video } from "lucide-react";
import { painPoints } from "@/lib/constants";
import SectionTitle from "./SectionTitle";

const icons = [Video, Scissors, Clock3];

export default function PainPoints() {
  return (
    <section className="bg-white section-pad">
      <div className="section-container">
        <div className="grid gap-12 lg:grid-cols-[0.9fr_1.1fr] lg:items-end">
          <SectionTitle
            title="精彩瞬间，总是来得太快。"
            subtitle="羽毛球节奏快、回合短、动作密集。朋友代拍不稳定，长视频难整理，精彩片段容易被淹没。Kwils 希望让每一位球友都能轻松记录、回看和分享自己的高光时刻。"
          />
          <div className="grid gap-4 md:grid-cols-3 lg:gap-5">
            {painPoints.map((item, index) => {
              const Icon = icons[index];
              return (
                <motion.article
                  key={item.title}
                  initial={{ opacity: 0, y: 24 }}
                  whileInView={{ opacity: 1, y: 0 }}
                  viewport={{ once: true, margin: "-70px" }}
                  transition={{ duration: 0.55, delay: index * 0.08, ease: "easeOut" }}
                  whileHover={{ y: -6 }}
                  className="group min-h-[260px] rounded-[28px] border border-black/[0.06] bg-[#f5f5f7] p-6 transition hover:bg-white hover:shadow-lift"
                >
                  <span className="grid size-12 place-items-center rounded-2xl bg-night text-mint transition group-hover:bg-mint group-hover:text-night">
                    <Icon className="size-5" />
                  </span>
                  <h3 className="mt-7 text-2xl font-semibold leading-tight text-ink">{item.title}</h3>
                  <p className="mt-4 text-base leading-7 text-muted">{item.description}</p>
                  <div className="mt-7 h-px bg-gradient-to-r from-mint via-sport to-transparent" />
                </motion.article>
              );
            })}
          </div>
        </div>
      </div>
    </section>
  );
}
