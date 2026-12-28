"use client";

import { motion } from "framer-motion";
import { ArrowUpRight } from "lucide-react";
import MediaImage from "./MediaImage";
import { ProductVisualVariant } from "./ProductVisual";

type SceneCardProps = {
  title: string;
  description: string;
  src: string;
  label: string;
  index: number;
  fallbackVariant?: ProductVisualVariant;
  className?: string;
  mediaClassName?: string;
};

export default function SceneCard({
  title,
  description,
  src,
  label,
  index,
  fallbackVariant,
  className = "",
  mediaClassName = "aspect-[1.12] md:aspect-[1.02]"
}: SceneCardProps) {
  return (
    <motion.article
      initial={{ opacity: 0, y: 30 }}
      whileInView={{ opacity: 1, y: 0 }}
      viewport={{ once: true, margin: "-80px" }}
      transition={{ duration: 0.62, delay: index * 0.08, ease: "easeOut" }}
      whileHover={{ y: -8 }}
      className={`group overflow-hidden rounded-[34px] border border-black/[0.06] bg-white shadow-lift ${className}`}
    >
      <MediaImage
        src={src}
        alt={title}
        badge={label}
        className={mediaClassName}
        imgClassName="transition duration-700 group-hover:scale-[1.045]"
        fallbackVariant={fallbackVariant}
      >
        <div className="absolute inset-0 bg-gradient-to-t from-night/86 via-night/10 to-transparent" />
        <div className="absolute bottom-5 left-5 right-5 z-20 text-white">
          <div className="mb-5 flex items-center justify-between">
            <span className="rounded-full bg-white/14 px-3 py-1 text-xs font-semibold backdrop-blur-xl">
              0{index + 1}
            </span>
            <span className="grid size-10 place-items-center rounded-full bg-white text-night transition group-hover:-translate-y-0.5 group-hover:translate-x-0.5">
              <ArrowUpRight className="size-4" />
            </span>
          </div>
          <h3 className="text-3xl font-semibold leading-tight">{title}</h3>
          <p className="mt-3 max-w-sm text-sm leading-6 text-white/72">{description}</p>
        </div>
      </MediaImage>
    </motion.article>
  );
}
