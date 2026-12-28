"use client";

import { motion } from "framer-motion";
import { CheckCircle2, Cloud, Play, ScanLine, Sparkles } from "lucide-react";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";

const clips = [
  { label: "Jump Smash", start: "01:42", width: "13%", left: "13%" },
  { label: "Defense Lift", start: "04:16", width: "11%", left: "34%" },
  { label: "18-Shot Rally", start: "07:28", width: "16%", left: "57%" },
  { label: "Net Kill", start: "09:08", width: "9%", left: "72%" },
  { label: "Match Point", start: "11:35", width: "12%", left: "84%" }
];

export default function AIEditingTimeline() {
  return (
    <div className="relative mt-14 overflow-hidden rounded-[36px] border border-white/[0.12] bg-carbon p-4 text-white shadow-glass md:p-6">
      <div className="absolute inset-0 bg-[radial-gradient(circle_at_24%_18%,rgba(32,227,178,.18),transparent_30%),radial-gradient(circle_at_84%_60%,rgba(22,119,255,.16),transparent_32%)]" />
      <div className="relative z-10 grid gap-5 lg:grid-cols-[1.05fr_.95fr]">
        <MediaImage
          src={media.aiTimelineFrame}
          alt="AI 高光剪辑真实视频封面"
          badge="Original Video · 12:48"
          className="min-h-[420px] rounded-[30px]"
        >
          <div className="absolute inset-0 bg-gradient-to-t from-night/90 via-night/14 to-transparent" />
          <div className="absolute left-5 right-5 top-5 z-20 flex items-center justify-between rounded-full border border-white/12 bg-night/48 px-4 py-2 text-xs font-semibold text-white/72 backdrop-blur-xl">
            <span>Court A · Doubles</span>
            <span className="text-mint">AI Processing</span>
          </div>
          <motion.div
            initial={{ x: "-18%" }}
            whileInView={{ x: "112%" }}
            viewport={{ once: true }}
            transition={{ duration: 1.8, ease: "easeInOut" }}
            className="absolute bottom-0 top-0 z-20 w-[18%] skew-x-[-12deg] bg-gradient-to-r from-transparent via-mint/24 to-transparent"
          />
        </MediaImage>

        <div className="rounded-[30px] border border-white/10 bg-white/[0.06] p-5 backdrop-blur-xl md:p-6">
          <div className="flex items-center justify-between gap-4">
            <div>
              <p className="text-sm font-semibold text-mint">AI Editing Timeline</p>
              <h3 className="mt-2 text-3xl font-semibold leading-tight">从 12:48 到 30 秒赛事感高光。</h3>
            </div>
            <span className="grid size-12 shrink-0 place-items-center rounded-2xl bg-mint text-night">
              <ScanLine className="size-5" />
            </span>
          </div>

          <div className="mt-7 rounded-3xl border border-white/10 bg-night/54 p-4">
            <div className="flex items-center justify-between text-xs font-semibold text-white/46">
              <span>Original · 12:48</span>
              <span>5 clips detected</span>
            </div>
            <div className="relative mt-4 h-3 rounded-full bg-white/10">
              {clips.map((clip) => (
                <span
                  key={clip.label}
                  className="absolute top-0 h-full rounded-full bg-gradient-to-r from-mint to-sport shadow-[0_0_22px_rgba(32,227,178,.28)]"
                  style={{ left: clip.left, width: clip.width }}
                />
              ))}
            </div>
            <div className="mt-5 grid gap-2">
              {clips.map((clip) => (
                <div key={clip.label} className="flex items-center justify-between rounded-2xl bg-white/[0.06] px-3 py-2">
                  <span className="text-sm font-semibold">{clip.label}</span>
                  <span className="text-xs text-white/42">{clip.start}</span>
                </div>
              ))}
            </div>
          </div>

          <div className="mt-5 grid gap-3 sm:grid-cols-3">
            {[
              { icon: Sparkles, label: "慢动作回合标记" },
              { icon: Play, label: "输出 30s 高光" },
              { icon: Cloud, label: "云端已保存" }
            ].map((item) => {
              const Icon = item.icon;
              return (
                <div key={item.label} className="rounded-2xl border border-white/10 bg-white/[0.06] p-4">
                  <Icon className="size-5 text-mint" />
                  <p className="mt-3 text-sm font-semibold leading-tight text-white/78">{item.label}</p>
                </div>
              );
            })}
          </div>

          <div className="mt-5 flex items-center gap-3 rounded-2xl bg-mint/12 p-4 text-sm font-semibold text-mint">
            <CheckCircle2 className="size-5" />
            AI 高光能力内测中，正式上线范围以小程序内测版本为准。
          </div>
        </div>
      </div>
    </div>
  );
}
