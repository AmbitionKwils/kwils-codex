"use client";

import { MotionConfig } from "framer-motion";
import type { ReactNode } from "react";
import { springLayout } from "@/lib/motion";

/** 全站动效配置：尊重系统「减少动态效果」，默认弹簧统一。 */
export default function MotionProvider({ children }: { children: ReactNode }) {
  return (
    <MotionConfig reducedMotion="user" transition={springLayout}>
      {children}
    </MotionConfig>
  );
}
