import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "./globals.css";

export const metadata: Metadata = {
  title: "Kwils | AI Badminton Recording Platform",
  description:
    "Kwils 是面向羽毛球玩家的 AI 智能录像与高光生成平台，帮助用户完成比赛记录、视频回看、AI 高光剪辑、云端保存、运动复盘和社区分享。",
  keywords: ["Kwils", "羽毛球", "AI 高光", "智能录像", "运动社区", "小程序"],
  icons: {
    icon: "/favicon.svg",
    shortcut: "/favicon.svg",
    apple: "/favicon.svg"
  },
  openGraph: {
    title: "Kwils | AI Badminton Recording Platform",
    description: "记录这一场，生成你的高光。",
    type: "website",
    locale: "zh_CN"
  }
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  themeColor: "#080A0F"
};

export default function RootLayout({
  children
}: Readonly<{
  children: ReactNode;
}>) {
  return (
    <html lang="zh-CN">
      <body>{children}</body>
    </html>
  );
}
