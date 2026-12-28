"use client";

import { motion } from "framer-motion";
import { ChevronDown } from "lucide-react";
import { faqItems } from "@/lib/constants";
import SectionTitle from "./SectionTitle";

export default function FAQ() {
  return (
    <section id="faq" className="bg-[#f5f5f7] section-pad">
      <div className="section-container grid gap-12 lg:grid-cols-[0.78fr_1.22fr]">
        <SectionTitle
          title="常见问题。"
          subtitle="关于内测状态、小程序边界、球馆合作和智能设备愿景，这里先把真实情况说清楚。"
        />

        <div className="space-y-4">
          {faqItems.map((item, index) => (
            <motion.details
              key={item.question}
              initial={{ opacity: 0, y: 20 }}
              whileInView={{ opacity: 1, y: 0 }}
              viewport={{ once: true, margin: "-80px" }}
              transition={{ duration: 0.5, delay: index * 0.04, ease: "easeOut" }}
              className="group rounded-[24px] border border-black/[0.06] bg-white p-5 open:bg-night open:text-white"
            >
              <summary className="flex cursor-pointer list-none items-center justify-between gap-4 text-lg font-semibold">
                {item.question}
                <ChevronDown className="size-5 shrink-0 text-muted transition group-open:rotate-180 group-open:text-mint" />
              </summary>
              <p className="mt-4 max-w-2xl text-base leading-7 text-muted group-open:text-white/[0.64]">
                {item.answer}
              </p>
            </motion.details>
          ))}
        </div>
      </div>
    </section>
  );
}
