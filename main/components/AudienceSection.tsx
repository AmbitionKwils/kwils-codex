"use client";

import { motion } from "framer-motion";
import { Building2, GraduationCap, Trophy, UserRound } from "lucide-react";
import { audiences } from "@/lib/constants";
import { audienceMedia } from "@/lib/media";
import MediaImage from "./MediaImage";
import SectionTitle from "./SectionTitle";

const icons = [UserRound, GraduationCap, Building2, Trophy];
const audienceFallbacks = ["match", "campus", "recording", "match"] as const;

export default function AudienceSection() {
  return (
    <section className="bg-white section-pad">
      <div className="section-container">
        <SectionTitle
          align="center"
          title="为认真打球的人设计。"
          subtitle="同一套录像和高光能力，可以服务个人复盘、社群内容、球馆训练和俱乐部赛事传播。"
        />

        <div className="mt-14 grid gap-5 md:grid-cols-2 xl:grid-cols-4">
          {audiences.map((audience, index) => {
            const Icon = icons[index];
            return (
              <motion.article
                key={audience.title}
                initial={{ opacity: 0, y: 26 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true, margin: "-80px" }}
                transition={{ duration: 0.55, delay: index * 0.06, ease: "easeOut" }}
                whileHover={{ y: -6 }}
                className="overflow-hidden rounded-[30px] border border-black/[0.06] bg-white transition hover:shadow-lift"
              >
                <MediaImage
                  src={audienceMedia[index]}
                  alt={audience.title}
                  className="aspect-[1.25]"
                  fallbackTitle={audience.accent}
                  fallbackVariant={audienceFallbacks[index]}
                >
                  <div className="absolute inset-0 bg-gradient-to-t from-night/82 via-transparent to-transparent" />
                  <span className="absolute bottom-4 right-4 z-20 grid size-12 place-items-center rounded-2xl bg-white text-night">
                    <Icon className="size-5" />
                  </span>
                </MediaImage>
                <div className="p-6">
                  <span className="rounded-full bg-fog px-3 py-1 text-xs font-semibold text-sport">
                    {audience.accent}
                  </span>
                  <h3 className="mt-8 text-2xl font-semibold leading-tight text-ink">{audience.title}</h3>
                  <p className="mt-4 text-base leading-7 text-muted">{audience.description}</p>
                </div>
              </motion.article>
            );
          })}
        </div>
      </div>
    </section>
  );
}
