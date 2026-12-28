"use client";

import { motion } from "framer-motion";
import { useState } from "react";
import {
  Activity,
  Camera,
  CheckCircle2,
  Cloud,
  Play,
  Scissors,
  Sparkles,
  UploadCloud
} from "lucide-react";

type PhoneVariant = "dashboard" | "record" | "library" | "highlight";

type PhoneMockupProps = {
  variant: PhoneVariant;
  title?: string;
  compact?: boolean;
  className?: string;
  screenshotSrc?: string;
};

function DashboardScreen() {
  return (
    <div className="flex h-full flex-col gap-4 p-5 text-white">
      <div className="mt-5 flex items-center justify-between">
        <div>
          <p className="text-xs text-white/[0.45]">Kwils Today</p>
          <h4 className="text-2xl font-semibold">晚上好，准备开局</h4>
        </div>
        <span className="grid size-10 place-items-center rounded-full bg-mint/[0.14] text-mint">
          <Activity className="size-5" />
        </span>
      </div>
      <div className="rounded-3xl bg-white/10 p-4">
        <p className="text-xs text-white/[0.48]">本周录像</p>
        <div className="mt-3 flex items-end justify-between">
          <strong className="text-4xl">12</strong>
          <span className="rounded-full bg-mint/[0.16] px-3 py-1 text-xs text-mint">+4 高光</span>
        </div>
        <div className="mt-4 grid grid-cols-7 gap-1">
          {Array.from({ length: 14 }).map((_, index) => (
            <span
              key={index}
              className={`h-12 rounded-full ${index % 3 === 0 ? "bg-mint" : "bg-white/[0.16]"}`}
            />
          ))}
        </div>
      </div>
      <div className="mock-court rounded-3xl p-4">
        <div className="rounded-2xl bg-night/[0.78] p-3">
          <p className="text-xs text-white/[0.48]">最近录像</p>
          <p className="mt-2 text-lg font-semibold">双打训练局 · 42:18</p>
        </div>
      </div>
      <button className="mt-auto rounded-2xl bg-mint py-4 text-sm font-semibold text-night">
        开始记录
      </button>
    </div>
  );
}

function RecordScreen() {
  return (
    <div className="flex h-full flex-col gap-4 p-5 text-white">
      <div className="mt-5 flex items-center justify-between">
        <div>
          <p className="text-xs text-white/[0.45]">Recording</p>
          <h4 className="text-2xl font-semibold">开始录像</h4>
        </div>
        <span className="rounded-full bg-highlight/[0.18] px-3 py-1 text-xs text-highlight">REC</span>
      </div>
      <div className="scan-sweep mock-court relative min-h-52 overflow-hidden rounded-3xl">
        <div className="absolute left-4 top-4 rounded-full bg-night/70 px-3 py-1 text-xs text-white/[0.72]">
          Court A · 1080p
        </div>
        <div className="absolute inset-x-6 bottom-6 rounded-2xl bg-night/[0.78] p-4">
          <div className="flex items-center gap-3">
            <span className="grid size-11 place-items-center rounded-full bg-highlight text-white">
              <Camera className="size-5" />
            </span>
            <div>
              <p className="text-xl font-semibold">00:18:42</p>
              <p className="text-xs text-white/[0.48]">自动保存中</p>
            </div>
          </div>
        </div>
      </div>
      <div className="grid grid-cols-2 gap-3">
        <button className="rounded-2xl bg-white/10 p-4 text-left">
          <UploadCloud className="size-5 text-mint" />
          <span className="mt-3 block text-sm font-semibold">导入视频</span>
        </button>
        <button className="rounded-2xl bg-white/10 p-4 text-left">
          <Cloud className="size-5 text-sport" />
          <span className="mt-3 block text-sm font-semibold">云端保存</span>
        </button>
      </div>
      <button className="mt-auto rounded-2xl bg-white py-4 text-sm font-semibold text-night">
        完成并保存
      </button>
    </div>
  );
}

function LibraryScreen() {
  const items = ["训练局", "城市挑战赛", "混双高光"];

  return (
    <div className="flex h-full flex-col gap-4 p-5 text-white">
      <div className="mt-5">
        <p className="text-xs text-white/[0.45]">Cloud Library</p>
        <h4 className="text-2xl font-semibold">录像库</h4>
      </div>
      <div className="grid grid-cols-3 gap-2">
        {["全部", "比赛", "高光"].map((item, index) => (
          <span
            key={item}
            className={`rounded-full px-3 py-2 text-center text-xs ${
              index === 0 ? "bg-mint text-night" : "bg-white/10 text-white/[0.64]"
            }`}
          >
            {item}
          </span>
        ))}
      </div>
      <div className="space-y-3">
        {items.map((item, index) => (
          <div key={item} className="rounded-3xl bg-white/10 p-4">
            <div className="flex items-center gap-3">
              <div className="grid size-14 place-items-center rounded-2xl bg-gradient-to-br from-sport/80 to-mint/40">
                <Play className="size-5 fill-white" />
              </div>
              <div>
                <p className="font-semibold">{item}</p>
                <p className="mt-1 text-xs text-white/[0.45]">{index + 2} 个片段 · 云端同步</p>
              </div>
            </div>
          </div>
        ))}
      </div>
      <div className="mt-auto rounded-3xl bg-sport/[0.16] p-4 text-sport">
        <CheckCircle2 className="size-5" />
        <p className="mt-3 text-sm font-semibold">所有录像已安全同步</p>
      </div>
    </div>
  );
}

function HighlightScreen() {
  return (
    <div className="flex h-full flex-col gap-4 p-5 text-white">
      <div className="mt-5 flex items-center justify-between">
        <div>
          <p className="text-xs text-white/[0.45]">AI Highlight</p>
          <h4 className="text-2xl font-semibold">生成高光</h4>
        </div>
        <Sparkles className="size-6 text-gold" />
      </div>
      <div className="scan-sweep rounded-3xl bg-white/10 p-4">
        <div className="mock-court aspect-video rounded-2xl" />
        <div className="mt-4 flex items-center justify-between">
          <span className="text-sm font-semibold">AI Processing</span>
          <span className="text-xs text-mint">76%</span>
        </div>
        <div className="mt-3 h-2 rounded-full bg-white/10">
          <div className="h-full w-3/4 rounded-full bg-gradient-to-r from-mint to-sport" />
        </div>
      </div>
      <div className="grid grid-cols-2 gap-3">
        {["速度感", "赛事感", "慢动作", "社群封面"].map((style, index) => (
          <span
            key={style}
            className={`rounded-2xl p-3 text-sm font-semibold ${
              index === 0 ? "bg-gold text-night" : "bg-white/10"
            }`}
          >
            {style}
          </span>
        ))}
      </div>
      <button className="mt-auto flex items-center justify-center gap-2 rounded-2xl bg-mint py-4 text-sm font-semibold text-night">
        <Scissors className="size-4" />
        一键生成
      </button>
    </div>
  );
}

export default function PhoneMockup({
  variant,
  title,
  compact = false,
  className = "",
  screenshotSrc
}: PhoneMockupProps) {
  const [screenshotFailed, setScreenshotFailed] = useState(!screenshotSrc);
  const screens = {
    dashboard: <DashboardScreen />,
    record: <RecordScreen />,
    library: <LibraryScreen />,
    highlight: <HighlightScreen />
  };

  return (
    <motion.div
      initial={{ opacity: 0, y: 34 }}
      whileInView={{ opacity: 1, y: 0 }}
      viewport={{ once: true, margin: "-80px" }}
      transition={{ duration: 0.7, ease: "easeOut" }}
      whileHover={{ y: -8 }}
      className={`mx-auto ${compact ? "w-full max-w-[250px]" : "w-full max-w-[300px]"} ${className}`}
    >
      <div className="phone-shell p-1">
        <div className="phone-screen">
          {screenshotSrc && !screenshotFailed ? (
            <img
              src={screenshotSrc}
              alt={title || `${variant} 小程序截图`}
              className="h-full min-h-[420px] w-full object-cover"
              loading="lazy"
              decoding="async"
              onError={() => setScreenshotFailed(true)}
            />
          ) : (
            screens[variant]
          )}
        </div>
      </div>
      {title ? <p className="mt-5 text-center text-sm font-semibold text-white/70">{title}</p> : null}
    </motion.div>
  );
}
