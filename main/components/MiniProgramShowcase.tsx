"use client";

import { motion } from "framer-motion";
import { miniProgramScreens } from "@/lib/constants";
import { media } from "@/lib/media";
import MediaImage from "./MediaImage";
import PhoneMockup from "./PhoneMockup";
import SectionTitle from "./SectionTitle";

const actionTags = ["开始录像", "导入视频", "AI 高光", "云端保存", "发布到发现"];

export default function MiniProgramShowcase() {
  return (
    <section id="mini-program" className="bg-[#f5f5f7] section-pad text-ink">
      <div className="section-container">
        <div className="grid gap-10 lg:grid-cols-[0.78fr_1.22fr] lg:items-start">
          <SectionTitle
            title="真正的使用，在小程序里完成。"
            subtitle="网站负责了解 Kwils，小程序负责真正使用 Kwils。内测版本将逐步承接训练录像、比赛导入、AI 剪辑、云空间管理和球友社区分享。"
          />
          <motion.div
            initial={{ opacity: 0, y: 24 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, margin: "-90px" }}
            transition={{ duration: 0.7, ease: "easeOut" }}
            className="rounded-[32px] border border-black/[0.06] bg-white p-4 shadow-lift md:p-6"
          >
            <div className="grid gap-4 text-sm text-muted md:grid-cols-3">
              <span className="rounded-2xl bg-[#f5f5f7] p-4">小程序内测入口筹备中</span>
              <span className="rounded-2xl bg-[#f5f5f7] p-4">录像与导入在小程序完成</span>
              <span className="rounded-2xl bg-[#f5f5f7] p-4">AI 高光能力内测开放</span>
            </div>
          </motion.div>
        </div>

        <div className="mt-16 grid gap-6 lg:grid-cols-[0.84fr_1.16fr] lg:items-stretch">
          <motion.div
            initial={{ opacity: 0, y: 34 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, margin: "-80px" }}
            transition={{ duration: 0.66, ease: "easeOut" }}
            className="relative min-h-[520px] overflow-hidden rounded-[36px] border border-black/[0.06] bg-night shadow-lift"
          >
            <MediaImage
              src={media.appInCourt}
              alt="用户在羽毛球馆使用 Kwils 小程序"
              className="absolute inset-0"
              fallbackTitle="In-court app scene"
              fallbackSubtitle="Replay starts on court"
              fallbackVariant="app"
            />
            <div className="absolute inset-0 bg-gradient-to-t from-night via-night/38 to-transparent" />
            <div className="absolute bottom-6 left-6 right-6 z-20 text-white">
              <p className="text-sm font-semibold uppercase tracking-[0.18em] text-mint">Mini Program In Court</p>
              <h3 className="mt-3 text-4xl font-semibold leading-tight">球场上完成记录，赛后马上复盘。</h3>
              <div className="mt-6 flex flex-wrap gap-2">
                {actionTags.map((tag) => (
                  <span key={tag} className="rounded-full border border-white/12 bg-white/10 px-3 py-1.5 text-xs font-semibold text-white/76 backdrop-blur-xl">
                    {tag}
                  </span>
                ))}
              </div>
            </div>
          </motion.div>

          <div className="grid gap-6 md:grid-cols-2">
            {miniProgramScreens.map((screen, index) => (
              <motion.article
                key={screen.title}
                initial={{ opacity: 0, y: 34 }}
                whileInView={{ opacity: 1, y: 0 }}
                viewport={{ once: true, margin: "-80px" }}
                transition={{ duration: 0.62, delay: index * 0.07, ease: "easeOut" }}
                className="rounded-[34px] border border-black/[0.06] bg-white p-4 shadow-lift"
              >
                <PhoneMockup variant={screen.variant} compact />
                <div className="mt-6 px-2 pb-2">
                  <h3 className="text-xl font-semibold">{screen.title}</h3>
                  <p className="mt-2 text-sm leading-6 text-muted">{screen.description}</p>
                </div>
              </motion.article>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
