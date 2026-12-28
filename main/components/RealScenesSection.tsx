"use client";

import { realSceneMedia } from "@/lib/media";
import SceneCard from "./SceneCard";
import SectionTitle from "./SectionTitle";

export default function RealScenesSection() {
  return (
    <section className="bg-[#f5f5f7] section-pad">
      <div className="section-container">
        <SectionTitle
          align="center"
          eyebrow="Real Court Stories"
          title="不只是录像，是把球场变成你的影像主场。"
          subtitle="从高水平训练、双打对抗到赛后复盘，Kwils 让每一次上场都有接近比赛回放的记录价值。"
          maxWidth="max-w-5xl"
        />

        <div className="mt-14 grid gap-5 lg:grid-cols-12">
          {realSceneMedia.map((scene, index) => {
            const layout =
              index === 0
                ? "lg:col-span-7"
                : index === 1
                  ? "lg:col-span-5"
                  : "lg:col-span-12";
            const mediaClassName = index === 2 ? "aspect-[2.1] min-h-[320px]" : "aspect-[1.08] min-h-[430px]";

            return (
              <SceneCard
                key={scene.title}
                {...scene}
                index={index}
                className={layout}
                mediaClassName={mediaClassName}
              />
            );
          })}
        </div>
      </div>
    </section>
  );
}
