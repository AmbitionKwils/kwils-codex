"use client";

import { motion } from "framer-motion";
import { Camera, Cloud, Scissors, Users } from "lucide-react";
import { features } from "@/lib/constants";
import { appleEaseSoft, springPress } from "@/lib/motion";
import { featureMedia } from "@/lib/media";
import MediaImage from "./MediaImage";
import SectionTitle from "./SectionTitle";

const featureIcons = [Camera, Scissors, Cloud, Users];
const featureFallbacks = ["recording", "replay", "cloud", "community"] as const;

export default function FeatureSection() {
  return (
    <section className="bg-[#f5f5f7] section-pad">
      <div className="section-container">
        <SectionTitle
          align="center"
          title="从录像到高光，一次完成。"
          subtitle="Kwils 把记录、整理、保存和分享串成一条自然的运动影像路径。"
        />

        <div className="mt-14 grid gap-5 md:grid-cols-2">
          {features.map((feature, index) => {
            const Icon = featureIcons[index];
            const featured = index === 1;
            return (
              <motion.article
                key={feature.title}
                initial={{ opacity: 0, y: 28, filter: "blur(6px)" }}
                whileInView={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                viewport={{ once: true, margin: "-80px" }}
                transition={{ duration: 0.66, delay: index * 0.07, ease: appleEaseSoft }}
                whileHover={{ y: -7, transition: springPress }}
                whileTap={{ scale: 0.995, transition: springPress }}
                className={`relative overflow-hidden rounded-[32px] transition ${
                  featured
                    ? "bg-night text-white shadow-glass"
                    : "border border-black/[0.06] bg-white text-ink shadow-lift"
                }`}
              >
                <MediaImage
                  src={featureMedia[index]}
                  alt={feature.title}
                  badge={feature.tag}
                  className="aspect-[1.72]"
                  fallbackVariant={featureFallbacks[index]}
                >
                  <div className="absolute inset-0 bg-gradient-to-t from-night/88 via-night/12 to-transparent" />
                  <div className="absolute bottom-4 left-4 right-4 z-20">
                    <div className="flex items-center justify-between">
                      <span className="text-sm font-semibold text-white/80">{feature.title}</span>
                      <span
                        className={`grid size-11 place-items-center rounded-2xl ${
                          featured ? "bg-mint text-night" : "bg-white text-night"
                        }`}
                      >
                        <Icon className="size-5" />
                      </span>
                    </div>
                  </div>
                </MediaImage>

                <div className="relative z-10 flex min-h-[245px] flex-col p-7">
                  <div className="flex items-center justify-between">
                    <span
                      className={`rounded-full px-3 py-1 text-xs font-semibold ${
                        featured ? "bg-white/10 text-mint" : "bg-[#f5f5f7] text-sport"
                      }`}
                    >
                      {feature.tag}
                    </span>
                    <span className={`text-xs font-semibold ${featured ? "text-white/36" : "text-muted"}`}>
                      0{index + 1}
                    </span>
                  </div>
                  <h3 className="mt-8 text-3xl font-semibold leading-tight">{feature.title}</h3>
                  <p className={`mt-4 max-w-md text-lg leading-8 ${featured ? "text-white/[0.68]" : "text-muted"}`}>
                    {feature.description}
                  </p>
                  <div className="mt-auto pt-9">
                    <div className={`h-px ${featured ? "bg-white/[0.14]" : "bg-black/[0.08]"}`} />
                    <p className={`mt-4 text-sm ${featured ? "text-white/[0.46]" : "text-muted"}`}>
                      {featured ? "内测能力逐步开放" : "产品能力持续迭代"}
                    </p>
                  </div>
                </div>
              </motion.article>
            );
          })}
        </div>
      </div>
    </section>
  );
}
