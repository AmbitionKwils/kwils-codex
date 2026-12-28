"use client";

import { ReactNode, useState } from "react";
import { Play } from "lucide-react";
import ProductVisual, { ProductVisualVariant } from "./ProductVisual";

type MediaImageProps = {
  src: string;
  alt: string;
  className?: string;
  imgClassName?: string;
  fallbackTitle?: string;
  fallbackSubtitle?: string;
  fallbackVariant?: ProductVisualVariant;
  badge?: string;
  showPlay?: boolean;
  priority?: boolean;
  children?: ReactNode;
};

export default function MediaImage({
  src,
  alt,
  className = "",
  imgClassName = "",
  fallbackTitle,
  fallbackSubtitle,
  fallbackVariant = "match",
  badge,
  showPlay = false,
  priority = false,
  children
}: MediaImageProps) {
  const [failed, setFailed] = useState(!src);

  return (
    <div className={`relative overflow-hidden bg-night ${className}`}>
      {!failed ? (
        <img
          src={src}
          alt={alt}
          loading={priority ? "eager" : "lazy"}
          fetchPriority={priority ? "high" : undefined}
          decoding="async"
          onError={() => setFailed(true)}
          className={`h-full w-full object-cover ${imgClassName}`}
        />
      ) : (
        <ProductVisual
          variant={fallbackVariant}
          title={fallbackTitle}
          subtitle={fallbackSubtitle}
          showCopy={false}
        />
      )}

      {badge ? (
        <span className="absolute left-4 top-4 z-20 rounded-full border border-white/12 bg-night/55 px-3 py-1.5 text-xs font-semibold text-white/76 backdrop-blur-xl">
          {badge}
        </span>
      ) : null}

      {showPlay ? (
        <span className="absolute left-1/2 top-1/2 z-20 grid size-14 -translate-x-1/2 -translate-y-1/2 place-items-center rounded-full border border-white/25 bg-white/18 text-white shadow-[0_20px_50px_rgba(0,0,0,.32)] backdrop-blur-2xl">
          <Play className="size-5 fill-white" />
        </span>
      ) : null}

      {children}
    </div>
  );
}
