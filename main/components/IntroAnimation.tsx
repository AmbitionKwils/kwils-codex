"use client";

import { CSSProperties, useEffect, useRef, useState } from "react";
import { motion } from "framer-motion";
import { X } from "lucide-react";

const openingWords = ["Keep", "Watching", "Inspiring", "Legendary", "Shots"];
const letterStartDelay = 0.58;
const letterStepDelay = 0.09;

type OpeningLetterStyle = CSSProperties & {
  "--letter-delay": string;
};

// ╔══════════════════════════════════════════════════════════════════╗
// ║  ⛔ PROTECTED: Opening Animation — OWNER APPROVAL REQUIRED ⛔   ║
// ║  Restored from the server original. Do NOT modify without       ║
// ║  explicit owner permission. Covers: component logic, video      ║
// ║  sources, brand text, skip button, timing, and transitions.     ║
// ║  Server source modified: 2026-05-24 by owner.                   ║
// ╚══════════════════════════════════════════════════════════════════╝
export default function IntroAnimation() {
  const [leaving, setLeaving] = useState(false);
  const [complete, setComplete] = useState(false);
  const closeStarted = useRef(false);

  function close() {
    if (closeStarted.current) return;
    closeStarted.current = true;
    setLeaving(true);
    window.setTimeout(() => setComplete(true), 520);
  }

  useEffect(() => {
    const fallbackTimer = window.setTimeout(close, 10000);
    return () => window.clearTimeout(fallbackTimer);
  }, []);

  if (complete) return null;

  let letterIndex = 0;

  return (
    <motion.div
      className="opening-overlay"
      initial={{ opacity: 1 }}
      animate={{ opacity: leaving ? 0 : 1 }}
      transition={{ duration: 0.52, ease: [0.22, 1, 0.36, 1] }}
    >
      <video
        className="opening-video"
        src="/assets/kwils-opening.mp4"
        autoPlay
        muted
        playsInline
        preload="auto"
        onEnded={close}
      />
      <video
        className="opening-video opening-video-ink"
        src="/assets/kwils-opening.mp4"
        autoPlay
        muted
        playsInline
        preload="auto"
        aria-hidden="true"
      />
      <div className="opening-brand" aria-hidden="true">
        <span>K</span>
        <strong>KWILS</strong>
      </div>
      <div className="opening-copy">
        <h1 aria-label={openingWords.join(" ")}>
          {openingWords.map((word) => (
            <span key={word} aria-hidden="true" className="opening-word">
              {Array.from(word).map((letter) => {
                const currentIndex = letterIndex;
                letterIndex += 1;

                return (
                  <span
                    key={`${word}-${currentIndex}-${letter}`}
                    className="opening-letter"
                    style={
                      {
                        "--letter-delay": `${letterStartDelay + currentIndex * letterStepDelay}s`
                      } as OpeningLetterStyle
                    }
                  >
                    {letter}
                  </span>
                );
              })}
            </span>
          ))}
        </h1>
      </div>
      <button className="opening-skip" onClick={close} aria-label="跳过开场动画">
        <X size={18} />
      </button>
    </motion.div>
  );
}
// ╔══════════════════════════════════════════════════════════════════╗
// ║  ⛔ END PROTECTED: Opening Animation                            ║
// ╚══════════════════════════════════════════════════════════════════╝
