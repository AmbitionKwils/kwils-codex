import type { Transition, Variants } from "framer-motion";

/**
 * 全站统一动效 token（Bézier Easing + Motion 弹簧）。
 * 苹果感来自克制与一致：所有入场共用同一条缓动曲线，
 * 所有布局/按压共用同一组弹簧参数，不逐处发明新数值。
 */

/** Apple 风格缓动：起步果断、尾段长减速（近似 iOS 默认曲线）。 */
export const appleEase = [0.32, 0.72, 0, 1] as const;

/** 更柔和的入场曲线，用于大标题与区块揭示。 */
export const appleEaseSoft = [0.22, 1, 0.36, 1] as const;

/** 布局让位弹簧：面板展开时相邻元素平滑让位（response≈0.45s，轻微过冲）。 */
export const springLayout: Transition = {
  type: "spring",
  stiffness: 260,
  damping: 30,
  mass: 0.9
};

/** 按压/悬停弹簧：短促回弹，无晃动。 */
export const springPress: Transition = {
  type: "spring",
  stiffness: 420,
  damping: 32,
  mass: 0.8
};

/** 导航指示 pill 跟随弹簧。 */
export const springPill: Transition = {
  type: "spring",
  stiffness: 380,
  damping: 34,
  mass: 0.9
};

export const fadeUp: Variants = {
  hidden: { opacity: 0, y: 28, filter: "blur(6px)" },
  visible: (delay: number = 0) => ({
    opacity: 1,
    y: 0,
    filter: "blur(0px)",
    transition: { duration: 0.72, delay, ease: appleEaseSoft }
  })
};

export const staggerParent: Variants = {
  hidden: {},
  visible: { transition: { staggerChildren: 0.07, delayChildren: 0.05 } }
};
