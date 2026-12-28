"use client";

import { useRef, useState } from "react";
import { Play } from "lucide-react";
import MediaImage from "./MediaImage";

type MediaVideoProps = {
  src: string;
  poster?: string;
  title: string;
  className?: string;
  videoClassName?: string;
  autoPlay?: boolean;
  muted?: boolean;
  loop?: boolean;
  playsInline?: boolean;
  preload?: "none" | "metadata" | "auto";
  controls?: boolean;
  overlay?: boolean;
};

export default function MediaVideo({
  src,
  poster,
  title,
  className = "",
  videoClassName = "",
  autoPlay = true,
  muted = true,
  loop = true,
  playsInline = true,
  preload = "metadata",
  controls = false,
  overlay = true
}: MediaVideoProps) {
  const [failed, setFailed] = useState(!src);
  const [paused, setPaused] = useState(!autoPlay);
  const videoRef = useRef<HTMLVideoElement>(null);

  async function startPlayback() {
    const video = videoRef.current;
    if (!video) return;

    try {
      await video.play();
    } catch {
      if (!video.muted) {
        video.muted = true;
        try {
          await video.play();
          return;
        } catch {
          // Keep the paused UI visible when the browser still rejects playback.
        }
      }

      setPaused(true);
    }
  }

  if (failed) {
    return (
      <MediaImage
        src={poster || ""}
        alt={`${title} poster`}
        className={className}
        fallbackTitle="Match replay"
        fallbackSubtitle="Rally moment detected"
        showPlay
      />
    );
  }

  return (
    <div className={`relative overflow-hidden bg-night ${className}`}>
      <video
        ref={videoRef}
        className={`h-full w-full object-cover ${videoClassName}`}
        src={src}
        poster={poster}
        autoPlay={autoPlay}
        muted={muted}
        loop={loop}
        playsInline={playsInline}
        preload={preload}
        controls={controls}
        onPlay={() => setPaused(false)}
        onPause={() => setPaused(true)}
        onError={() => setFailed(true)}
        aria-label={title}
      />
      {overlay ? <div className="absolute inset-0 bg-gradient-to-t from-night/82 via-night/30 to-night/38" /> : null}
      {controls && paused ? (
        <button
          type="button"
          onClick={startPlayback}
          className="absolute left-1/2 top-1/2 z-20 grid size-16 -translate-x-1/2 -translate-y-1/2 place-items-center rounded-full border border-white/24 bg-night/62 text-white shadow-[0_20px_60px_rgba(0,0,0,.42)] backdrop-blur-xl transition hover:scale-105 hover:bg-mint hover:text-night"
          aria-label={`播放${title}`}
        >
          <Play className="ml-1 size-6 fill-current" />
        </button>
      ) : null}
    </div>
  );
}
