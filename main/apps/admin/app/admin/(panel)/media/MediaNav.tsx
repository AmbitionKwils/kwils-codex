"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

const TABS: { slug: string; label: string }[] = [
  { slug: "dashboard", label: "总览" },
  { slug: "recordings", label: "录像" },
  { slug: "assets", label: "媒体资产" },
  { slug: "ai-jobs", label: "AI 任务" },
  { slug: "exports", label: "导出" },
  { slug: "providers", label: "Provider" },
  { slug: "models", label: "模型" },
  { slug: "config", label: "配置" },
  { slug: "failed-jobs", label: "失败任务" },
  { slug: "audit", label: "审计日志" },
];

export default function MediaNav() {
  const pathname = usePathname();
  return (
    <div className="mb-6 flex flex-wrap gap-2">
      {TABS.map((t) => {
        const href = `/admin/media/${t.slug}`;
        const active = pathname === href;
        return (
          <Link
            key={t.slug}
            href={href}
            className={`rounded-xl px-3.5 py-2 text-sm font-semibold transition ${
              active ? "bg-sport text-white" : "bg-white text-muted hover:text-ink border border-black/5"
            }`}
          >
            {t.label}
          </Link>
        );
      })}
    </div>
  );
}
