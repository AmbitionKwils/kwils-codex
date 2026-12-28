"use client";

import { motion } from "framer-motion";
import { Play, Sparkles } from "lucide-react";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";

type VideoCardProps = {
  title: string;
  meta: string;
  coverSrc?: string;
  accent?: "blue" | "green" | "orange" | "purple";
  className?: string;
};

const accentMap = {
  blue: "from-sport/90 to-sport/20 text-sport",
  green: "from-mint/90 to-mint/20 text-mint",
  orange: "from-highlight/90 to-highlight/20 text-highlight",
  purple: "from-pulse/90 to-pulse/20 text-pulse"
};

export default function VideoCard({
  title,
  meta,
  coverSrc = media.sceneHighlight,
  accent = "green",
  className = ""
}: VideoCardProps) {
  return (
    <motion.article
      initial={{ opacity: 0, y: 18 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.7, ease: "easeOut" }}
      className={`glass-border scan-sweep rounded-3xl p-4 shadow-glass ${className}`}
    >
      <MediaImage
        src={coverSrc}
        alt={title}
        className="aspect-video rounded-2xl"
        fallbackTitle="Highlight footage"
        fallbackSubtitle="Rally moment detected"
      >
        <div className="absolute inset-0 bg-gradient-to-t from-night via-night/25 to-transparent" />
        <div className={`absolute left-3 top-3 rounded-full bg-gradient-to-r px-3 py-1 text-xs font-semibold ${accentMap[accent]}`}>
          AI Clip
        </div>
        <div className="absolute inset-0 grid place-items-center">
          <span className="grid size-12 place-items-center rounded-full bg-white/[0.18] text-white backdrop-blur-xl">
            <Play className="size-5 fill-white" />
          </span>
        </div>
      </MediaImage>
      <div className="mt-4 flex items-start justify-between gap-4">
        <div>
          <h3 className="text-base font-semibold text-white">{title}</h3>
          <p className="mt-1 text-sm text-white/[0.58]">{meta}</p>
        </div>
        <span className="grid size-9 shrink-0 place-items-center rounded-full bg-mint/[0.12] text-mint">
          <Sparkles className="size-4" />
        </span>
      </div>
    </motion.article>
  );
}
