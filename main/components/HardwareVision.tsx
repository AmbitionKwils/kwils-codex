"use client";

import { motion } from "framer-motion";
import { Cpu, Focus, ScanLine, Wifi } from "lucide-react";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";
import SectionTitle from "./SectionTitle";

export default function HardwareVision() {
  return (
    <section id="hardware" className="bg-night section-pad text-white">
      <div className="section-container grid gap-12 lg:grid-cols-[0.92fr_1.08fr] lg:items-center">
        <SectionTitle
          tone="dark"
          title="从软件，到智能球场记录设备。"
          subtitle="Kwils 正在探索面向羽毛球场景的智能拍摄设备，通过视觉识别、自动构图和云端视频处理，让球场记录变得更自动、更稳定。"
        />

        <motion.div
          initial={{ opacity: 0, y: 30 }}
          whileInView={{ opacity: 1, y: 0 }}
          viewport={{ once: true, margin: "-80px" }}
          transition={{ duration: 0.7, ease: "easeOut" }}
          className="relative overflow-hidden rounded-[38px] border border-white/[0.12] bg-carbon p-6 text-white shadow-glass"
        >
          <MediaImage
            src={media.hardwareVision}
            alt="球场边智能拍摄设备愿景图"
            className="absolute inset-0 opacity-70"
            fallbackTitle="Hardware vision footage"
            fallbackSubtitle="Court-side recording future"
            fallbackVariant="hardware"
          />
          <div className="absolute inset-0 bg-gradient-to-br from-night via-night/[0.78] to-carbon" />
          <div className="relative z-10">
            <div className="mock-court relative min-h-[420px] overflow-hidden rounded-[30px] border border-white/10">
              <div className="absolute inset-8 rounded-[26px] border border-mint/[0.45]" />
              <div className="absolute left-12 top-14 rounded-full bg-mint/[0.16] px-3 py-1 text-xs font-semibold text-mint">
                Auto Framing
              </div>
              <div className="absolute right-10 top-24 rounded-full bg-sport/[0.18] px-3 py-1 text-xs font-semibold text-sport">
                Vision Tracking
              </div>
              <div className="absolute bottom-12 left-1/2 w-44 -translate-x-1/2">
                <div className="mx-auto h-20 w-28 rounded-[26px] border border-white/20 bg-gradient-to-br from-white/[0.18] to-white/5 shadow-glass" />
                <div className="mx-auto mt-2 h-24 w-12 rounded-b-[28px] rounded-t-xl bg-gradient-to-b from-white/[0.18] to-white/5" />
                <div className="mx-auto mt-2 h-4 w-36 rounded-full bg-white/[0.12]" />
              </div>
              <div className="absolute left-1/2 top-1/2 size-20 -translate-x-1/2 -translate-y-1/2 rounded-full border border-mint/70" />
              <ScanLine className="absolute left-1/2 top-1/2 size-8 -translate-x-1/2 -translate-y-1/2 text-mint" />
            </div>

            <div className="mt-5 grid gap-3 md:grid-cols-3">
              {[
                { label: "视觉识别", icon: Cpu },
                { label: "自动构图", icon: Focus },
                { label: "云端处理", icon: Wifi }
              ].map((item) => {
                const Icon = item.icon;
                return (
                  <div key={item.label} className="rounded-2xl border border-white/10 bg-white/[0.06] p-4">
                    <Icon className="size-5 text-mint" />
                    <p className="mt-3 text-sm font-semibold">{item.label}</p>
                  </div>
                );
              })}
            </div>
          </div>
        </motion.div>
      </div>
    </section>
  );
}
