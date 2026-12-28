"use client";

import { motion } from "framer-motion";
import { Cloud, Scissors, Share2, Sparkles, UploadCloud } from "lucide-react";
import { workflowSteps } from "@/lib/constants";
import AIEditingTimeline from "./AIEditingTimeline";
import SectionTitle from "./SectionTitle";

const icons = [UploadCloud, Cloud, Sparkles, Scissors, Share2];

export default function AIWorkflow() {
  return (
    <section id="ai-highlight" className="bg-night section-pad text-white">
      <div className="section-container">
        <SectionTitle
          align="center"
          tone="dark"
          title="AI 帮你把长视频剪成比赛回放。"
          subtitle="从慢动作、回合标记到高光片段，复杂的视频处理被收束成一个清晰流程。"
        />

        <div className="relative mt-16 overflow-hidden rounded-[36px] border border-white/[0.12] bg-carbon p-5 text-white shadow-glass md:p-8">
          <div className="absolute inset-0 bg-gradient-to-br from-night via-night/[0.86] to-carbon" />
          <div className="court-field !inset-x-[-30%] !bottom-[-25%] !h-[46%] opacity-[0.45]" aria-hidden="true" />
          <div className="relative z-10">
            <div className="scan-sweep rounded-[28px] border border-white/10 bg-white/[0.06] p-5 md:p-6">
              <div className="flex flex-col gap-5 md:flex-row md:items-center md:justify-between">
                <div>
                  <p className="text-sm font-semibold text-mint">AI Processing</p>
                  <h3 className="mt-2 text-3xl font-semibold">自动识别回合、慢动作与高光点</h3>
                </div>
                <div className="w-full max-w-xs rounded-2xl bg-white/[0.08] p-4">
                  <div className="flex items-center justify-between text-sm">
                    <span className="text-white/[0.58]">Highlight confidence</span>
                    <span className="font-semibold text-mint">86%</span>
                  </div>
                  <div className="mt-3 h-2 overflow-hidden rounded-full bg-white/10">
                    <motion.div
                      initial={{ width: "18%" }}
                      whileInView={{ width: "86%" }}
                      viewport={{ once: true }}
                      transition={{ duration: 1.1, ease: "easeOut" }}
                      className="h-full rounded-full bg-gradient-to-r from-mint via-sport to-pulse"
                    />
                  </div>
                </div>
              </div>
            </div>

            <div className="relative mt-8 grid gap-4 lg:grid-cols-5">
              <div className="absolute left-[10%] right-[10%] top-10 hidden h-px bg-gradient-to-r from-transparent via-mint/70 to-transparent lg:block" />
              {workflowSteps.map((step, index) => {
                const Icon = icons[index];
                return (
                  <motion.article
                    key={step}
                    initial={{ opacity: 0, y: 26 }}
                    whileInView={{ opacity: 1, y: 0 }}
                    viewport={{ once: true, margin: "-80px" }}
                    transition={{ duration: 0.55, delay: index * 0.1, ease: "easeOut" }}
                    className="relative rounded-[26px] border border-white/10 bg-white/[0.07] p-5 backdrop-blur-xl"
                  >
                    <span className="grid size-11 place-items-center rounded-2xl bg-mint text-night">
                      <Icon className="size-5" />
                    </span>
                    <p className="mt-8 text-lg font-semibold leading-tight">{step}</p>
                    <p className="mt-3 text-xs font-semibold text-white/[0.38]">STEP {index + 1}</p>
                  </motion.article>
                );
              })}
            </div>
          </div>
        </div>

        <AIEditingTimeline />
      </div>
    </section>
  );
}
