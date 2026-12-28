"use client";

import { motion } from "framer-motion";
import { ArrowRight, Handshake, ShieldCheck } from "lucide-react";
import { partnershipTypes } from "@/lib/constants";
import { partnershipMedia } from "@/lib/media";
import MediaImage from "./MediaImage";

const partnershipFallbacks = ["partner", "match", "campus", "gear"] as const;

export default function PartnershipSection() {
  return (
    <section id="partners" className="bg-[#f5f5f7] py-24 text-white md:py-32">
      <div className="section-container">
        <div className="relative overflow-hidden rounded-[40px] border border-white/10 bg-white/[0.06] p-6 shadow-glass md:p-10 lg:p-14">
          <div className="absolute inset-0 bg-gradient-to-br from-night via-night/[0.88] to-carbon" />
          <div className="court-field !bottom-[-34%] opacity-[0.35]" aria-hidden="true" />
          <div className="relative z-10 grid gap-12 lg:grid-cols-[1fr_.88fr] lg:items-center">
            <motion.div
              initial={{ opacity: 0, y: 28 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, margin: "-80px" }}
              transition={{ duration: 0.65, ease: "easeOut" }}
            >
              <div className="mb-8 inline-flex items-center gap-2 rounded-full border border-mint/20 bg-mint/10 px-4 py-2 text-sm font-semibold text-mint">
                <ShieldCheck className="size-4" />
                Early Partner Program
              </div>
              <h2 className="text-balance text-4xl font-semibold leading-[1.06] md:text-6xl">
                寻找早期合作伙伴。
              </h2>
              <p className="mt-6 max-w-2xl text-lg leading-8 text-white/[0.68] md:text-xl">
                如果你是球馆、赛事组织者、羽毛球社群或运动品牌，欢迎与 Kwils
                一起探索智能运动录像的新场景。
              </p>
              <div className="mt-6 flex flex-wrap gap-2">
                {partnershipTypes.map((type) => (
                  <span key={type} className="rounded-full border border-white/12 bg-white/[0.08] px-3 py-1.5 text-xs font-semibold text-white/68">
                    {type}
                  </span>
                ))}
              </div>
              <div className="mt-8 flex flex-col gap-3 sm:flex-row">
                <a
                  href="#beta"
                  className="group inline-flex items-center justify-center gap-2 rounded-full bg-mint px-6 py-3.5 text-base font-semibold text-night transition hover:bg-white active:scale-[0.98]"
                >
                  申请合作
                  <ArrowRight className="size-4 transition group-hover:translate-x-0.5" />
                </a>
                <a
                  href="#beta"
                  className="inline-flex items-center justify-center rounded-full border border-white/[0.16] bg-white/[0.08] px-6 py-3.5 text-base font-semibold text-white transition hover:bg-white/[0.14] active:scale-[0.98]"
                >
                  加入内测
                </a>
              </div>
            </motion.div>

            <motion.div
              initial={{ opacity: 0, y: 28 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, margin: "-80px" }}
              transition={{ duration: 0.65, delay: 0.08, ease: "easeOut" }}
              className="grid grid-cols-2 gap-3"
            >
              {partnershipTypes.slice(0, 4).map((type, index) => (
                <div key={type} className="group overflow-hidden rounded-[28px] border border-white/10 bg-white/[0.07] backdrop-blur-xl">
                  <MediaImage
                    src={partnershipMedia[index]}
                    alt={type}
                    className="aspect-[1.25]"
                    fallbackTitle={type}
                    fallbackVariant={partnershipFallbacks[index]}
                  >
                    <div className="absolute inset-0 bg-gradient-to-t from-night/86 via-night/8 to-transparent" />
                    <div className="absolute bottom-3 left-3 right-3 z-20 flex items-center justify-between">
                      <span className="grid size-9 place-items-center rounded-2xl bg-mint/[0.16] text-mint backdrop-blur-xl">
                        <Handshake className="size-4" />
                      </span>
                      <span className="text-xs font-semibold text-white/50">0{index + 1}</span>
                    </div>
                  </MediaImage>
                  <div className="p-4">
                    <span className="text-base font-semibold">{type}</span>
                  </div>
                </div>
              ))}
            </motion.div>
          </div>
        </div>
      </div>
    </section>
  );
}
