"use client";

import { useState } from "react";
import { AnimatePresence, motion } from "framer-motion";
import { ChevronDown } from "lucide-react";
import { faqItems } from "@/lib/constants";
import { appleEaseSoft, springLayout, springPress } from "@/lib/motion";
import SectionTitle from "./SectionTitle";

/**
 * FAQ 手风琴：Motion 布局弹簧——展开一项时相邻卡片平滑让位，
 * 高度动画带轻微过冲，接近 iOS 列表展开的手感。
 */
export default function FAQ() {
  const [openIndex, setOpenIndex] = useState<number | null>(0);

  return (
    <section id="faq" className="bg-[#f5f5f7] section-pad">
      <div className="section-container grid gap-12 lg:grid-cols-[0.78fr_1.22fr]">
        <SectionTitle
          title="常见问题。"
          subtitle="关于内测状态、小程序边界、球馆合作和智能设备愿景，这里先把真实情况说清楚。"
        />

        <div className="space-y-4">
          {faqItems.map((item, index) => {
            const open = openIndex === index;
            return (
              <motion.div
                key={item.question}
                layout
                initial={{ opacity: 0, y: 20 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true, margin: "-80px" }}
                transition={{
                  layout: springLayout,
                  duration: 0.55,
                  delay: index * 0.04,
                  ease: appleEaseSoft
                }}
                className={`overflow-hidden rounded-[24px] border transition-colors duration-300 ${
                  open
                    ? "border-transparent bg-night text-white"
                    : "border-black/[0.06] bg-white"
                }`}
              >
                <button
                  type="button"
                  aria-expanded={open}
                  onClick={() => setOpenIndex(open ? null : index)}
                  className="flex w-full items-center justify-between gap-4 p-5 text-left text-lg font-semibold"
                >
                  {item.question}
                  <motion.span
                    animate={{ rotate: open ? 180 : 0 }}
                    transition={springPress}
                    className="shrink-0"
                  >
                    <ChevronDown className={`size-5 ${open ? "text-mint" : "text-muted"}`} />
                  </motion.span>
                </button>
                <AnimatePresence initial={false}>
                  {open ? (
                    <motion.div
                      key="answer"
                      initial={{ height: 0, opacity: 0 }}
                      animate={{ height: "auto", opacity: 1 }}
                      exit={{ height: 0, opacity: 0 }}
                      transition={springLayout}
                    >
                      <p className="max-w-2xl px-5 pb-5 text-base leading-7 text-white/[0.64]">
                        {item.answer}
                      </p>
                    </motion.div>
                  ) : null}
                </AnimatePresence>
              </motion.div>
            );
          })}
        </div>
      </div>
    </section>
  );
}
