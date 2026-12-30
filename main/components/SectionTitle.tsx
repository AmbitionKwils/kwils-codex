"use client";

import { motion } from "framer-motion";
import { appleEaseSoft } from "@/lib/motion";

type SectionTitleProps = {
  eyebrow?: string;
  title: string;
  subtitle?: string;
  align?: "left" | "center";
  tone?: "dark" | "light";
  maxWidth?: string;
};

export default function SectionTitle({
  eyebrow,
  title,
  subtitle,
  align = "left",
  tone = "light",
  maxWidth = "max-w-3xl"
}: SectionTitleProps) {
  const centered = align === "center";
  const dark = tone === "dark";

  return (
    <motion.div
      initial={{ opacity: 0, y: 28, filter: "blur(6px)" }}
      whileInView={{ opacity: 1, y: 0, filter: "blur(0px)" }}
      viewport={{ once: true, margin: "-80px" }}
      transition={{ duration: 0.72, ease: appleEaseSoft }}
      className={`${maxWidth} ${centered ? "mx-auto text-center" : ""}`}
    >
      {eyebrow ? (
        <p
          className={`mb-4 text-sm font-semibold uppercase tracking-[0.18em] ${
            dark ? "text-mint" : "text-sport"
          }`}
        >
          {eyebrow}
        </p>
      ) : null}
      <h2
        className={`text-balance text-4xl font-semibold leading-[1.06] md:text-6xl ${
          dark ? "text-white" : "text-ink"
        }`}
      >
        {title}
      </h2>
      {subtitle ? (
        <p
          className={`mt-5 text-pretty text-lg leading-8 md:text-xl ${
            dark ? "text-white/[0.68]" : "text-muted"
          }`}
        >
          {subtitle}
        </p>
      ) : null}
    </motion.div>
  );
}
