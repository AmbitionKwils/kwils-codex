"use client";

import { motion } from "framer-motion";
import { Bookmark, Heart, MessageCircle, Sparkles } from "lucide-react";
import MediaImage from "./MediaImage";
import { ProductVisualVariant } from "./ProductVisual";

type VideoCommunityCardProps = {
  cover: string;
  title: string;
  author: string;
  venue: string;
  tags: string[];
  likes: string;
  comments: string;
  saves: string;
  index: number;
  fallbackVariant?: ProductVisualVariant;
};

export default function VideoCommunityCard({
  cover,
  title,
  author,
  venue,
  tags,
  likes,
  comments,
  saves,
  index,
  fallbackVariant
}: VideoCommunityCardProps) {
  return (
    <motion.article
      initial={{ opacity: 0, y: 28 }}
      whileInView={{ opacity: 1, y: 0 }}
      viewport={{ once: true, margin: "-80px" }}
      transition={{ duration: 0.55, delay: index * 0.06, ease: "easeOut" }}
      whileHover={{ y: -7 }}
      className="overflow-hidden rounded-[30px] border border-black/[0.06] bg-white shadow-lift"
    >
      <MediaImage
        src={cover}
        alt={title}
        className="aspect-[1.28]"
        badge="Kwils Discover"
        fallbackVariant={fallbackVariant}
      >
        <div className="absolute inset-0 bg-gradient-to-t from-night/88 via-night/8 to-transparent" />
        <div className="absolute bottom-4 left-4 right-4 z-20">
          <div className="flex flex-wrap gap-2">
            {tags.map((tag) => (
              <span key={tag} className="rounded-full bg-white/14 px-2.5 py-1 text-xs font-semibold text-white backdrop-blur-xl">
                {tag}
              </span>
            ))}
          </div>
        </div>
      </MediaImage>
      <div className="p-5">
        <div className="flex items-center gap-3">
          <div className="grid size-11 place-items-center rounded-full bg-gradient-to-br from-night to-carbon text-sm font-black text-mint">
            {author.slice(0, 1)}
          </div>
          <div>
            <p className="text-sm font-semibold text-ink">{author}</p>
            <p className="text-xs text-muted">{venue}</p>
          </div>
        </div>
        <h3 className="mt-5 text-xl font-semibold leading-tight text-ink">{title}</h3>
        <div className="mt-5 flex flex-wrap gap-2 text-xs font-semibold text-muted">
          <span className="inline-flex items-center gap-1 rounded-full bg-[#f5f5f7] px-3 py-2">
            <Heart className="size-3.5" /> {likes}
          </span>
          <span className="inline-flex items-center gap-1 rounded-full bg-[#f5f5f7] px-3 py-2">
            <MessageCircle className="size-3.5" /> {comments}
          </span>
          <span className="inline-flex items-center gap-1 rounded-full bg-[#f5f5f7] px-3 py-2">
            <Bookmark className="size-3.5" /> {saves}
          </span>
          <span className="ml-auto inline-flex h-9 items-center gap-1.5 rounded-full bg-night px-3 text-[11px] text-white">
            <Sparkles className="size-3.5 text-mint" />
            内测预览
          </span>
        </div>
      </div>
    </motion.article>
  );
}
