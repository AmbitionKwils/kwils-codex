"use client";

import { motion, useReducedMotion } from "framer-motion";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";

export default function HeroVideoBackdrop() {
  const reduceMotion = useReducedMotion();

  return (
    <div className="absolute inset-0 overflow-hidden bg-night" aria-hidden="true">
      <MediaImage
        src={media.heroPoster}
        alt="职业级羽毛球赛事氛围"
        className="absolute inset-0"
        imgClassName="object-[58%_center] opacity-[0.94] md:object-contain md:object-right"
        priority
      />
      <div className="absolute inset-0 bg-[radial-gradient(circle_at_68%_50%,rgba(32,227,178,.11),transparent_30%),linear-gradient(90deg,rgba(8,10,15,.98)_0%,rgba(8,10,15,.91)_34%,rgba(8,10,15,.36)_68%,rgba(8,10,15,.72)_100%),linear-gradient(180deg,rgba(8,10,15,.42),transparent_52%,rgba(8,10,15,.78))]" />
      <div className="absolute inset-x-0 bottom-0 h-32 bg-gradient-to-t from-night to-transparent" />
      <div className="hero-video-court opacity-30" />
      <motion.div
        animate={reduceMotion ? undefined : { x: ["-12%", "118%"] }}
        transition={{ duration: 7.2, repeat: Infinity, ease: "easeInOut" }}
        className="absolute left-0 top-[32%] h-px w-[38%] rotate-[-15deg] bg-gradient-to-r from-transparent via-mint to-transparent opacity-55"
      />
      <motion.div
        animate={reduceMotion ? undefined : { x: ["112%", "-22%"] }}
        transition={{ duration: 8.4, repeat: Infinity, ease: "easeInOut", delay: 0.5 }}
        className="absolute right-0 top-[59%] h-px w-[32%] rotate-[-15deg] bg-gradient-to-r from-transparent via-sport to-transparent opacity-48"
      />
    </div>
  );
}
