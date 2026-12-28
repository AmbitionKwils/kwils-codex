"use client";

import { communityMedia } from "@/lib/media";
import SectionTitle from "./SectionTitle";
import VideoCommunityCard from "./VideoCommunityCard";

const communityPosts = [
  {
    title: "今晚双打最后一分，后场起跳杀球",
    author: "Kira",
    venue: "青岛 · 市南羽毛球馆",
    tags: ["双打", "高光", "青岛"],
    likes: "1.8k",
    comments: "126",
    saves: "342"
  },
  {
    title: "反手过渡怎么练？看这一组复盘",
    author: "Coach Li",
    venue: "上海 · 周三训练局",
    tags: ["训练", "复盘"],
    likes: "824",
    comments: "58",
    saves: "210"
  },
  {
    title: "今晚 8 点约一场中高级双打",
    author: "Rally Club",
    venue: "杭州 · 城西球馆",
    tags: ["约球", "双打"],
    likes: "306",
    comments: "41",
    saves: "67"
  },
  {
    title: "这双球鞋启动够稳吗？",
    author: "Anna",
    venue: "深圳 · 装备交流",
    tags: ["装备", "交流"],
    likes: "512",
    comments: "93",
    saves: "118"
  }
];
const communityFallbacks = ["match", "replay", "community", "gear"] as const;

export default function CommunitySection() {
  return (
    <section id="community" className="bg-[#f5f5f7] section-pad">
      <div className="section-container">
        <div className="grid gap-12 lg:grid-cols-[0.76fr_1.24fr] lg:items-start">
          <SectionTitle
            title="高光不只是保存，也可以被看见。"
            subtitle="在 Kwils，球友可以发布精彩回合、讨论技术动作、分享装备体验、约球训练和做赛后复盘。录像不只是文件，而是连接球员文化的运动内容。"
          />

          <div className="grid gap-5 md:grid-cols-2">
            {communityPosts.map((post, index) => (
              <VideoCommunityCard
                key={post.title}
                {...post}
                cover={communityMedia[index]}
                index={index}
                fallbackVariant={communityFallbacks[index]}
              />
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
