import Link from "next/link";
import { requireSession } from "@/lib/admin/session";
import { visibleNav } from "@/lib/admin/nav";
import { ICONS } from "../icons";
import GoalProgressCard from "./GoalProgressCard";

export default async function DashboardPage() {
  const session = await requireSession();
  const modules = visibleNav(session.role).filter((m) => m.slug !== "dashboard");

  const stats =
    session.role === "ai_admin"
      ? [
          { label: "进行中训练", value: "1", tone: "text-pulse" },
          { label: "已发布模型", value: "1", tone: "text-sport" },
          { label: "待标注任务", value: "27", tone: "text-highlight" },
          { label: "AI 任务队列", value: "0", tone: "text-mint" },
        ]
      : session.role === "venue_admin"
      ? [
          { label: "在管场馆", value: "1", tone: "text-sport" },
          { label: "在线设备", value: "3", tone: "text-mint" },
          { label: "可约球场", value: "3", tone: "text-highlight" },
          { label: "今日排期", value: "8", tone: "text-pulse" },
        ]
      : session.role === "reviewer"
      ? [
          { label: "待审内容", value: "12", tone: "text-highlight" },
          { label: "待处理举报", value: "5", tone: "text-sport" },
          { label: "今日已处理", value: "31", tone: "text-mint" },
          { label: "升级处理", value: "1", tone: "text-pulse" },
        ]
      : [
          { label: "总用户", value: "—", tone: "text-sport" },
          { label: "今日新增", value: "—", tone: "text-mint" },
          { label: "待处理举报", value: "5", tone: "text-highlight" },
          { label: "进行中约球", value: "6", tone: "text-pulse" },
        ];

  return (
    <div className="mx-auto max-w-7xl">
      {/* 运营首页 Hero(中性,突出媒体运营) */}
      <div className="rounded-3xl border border-black/5 bg-gradient-to-r from-sport/10 to-pulse/10 p-8 shadow-sm">
        <div className="text-xs font-semibold text-sport">KWILS 运营管理后台</div>
        <h1 className="mt-1 text-2xl font-black text-ink">你好，{session.name}</h1>
        <p className="mt-2 max-w-2xl text-sm text-muted">
          后台已上线<strong>媒体运营(Media Operations)</strong>:录像 / 媒体资产 / AI 任务 / 失败任务 / 导出 / 审计 全链路真实数据与运维。
        </p>
        <div className="mt-4 flex flex-wrap gap-2">
          <Link href="/admin/media/dashboard" className="rounded-xl bg-sport px-4 py-2 text-sm font-semibold text-white hover:brightness-110">进入媒体控制台</Link>
          <Link href="/admin/media/ai-jobs" className="rounded-xl border border-black/10 bg-white px-4 py-2 text-sm font-semibold text-ink">AI 任务</Link>
          <Link href="/admin/media/failed-jobs" className="rounded-xl border border-black/10 bg-white px-4 py-2 text-sm font-semibold text-ink">失败任务</Link>
        </div>
      </div>

      <GoalProgressCard />

      {/* 概览数字 */}
      <div className="mt-6 grid grid-cols-2 gap-4 lg:grid-cols-4">
        {stats.map((s) => (
          <div key={s.label} className="rounded-2xl border border-black/5 bg-white p-5 shadow-sm">
            <div className={`text-3xl font-black ${s.tone}`}>{s.value}</div>
            <div className="mt-1 text-sm text-muted">{s.label}</div>
          </div>
        ))}
      </div>

      {/* 可访问模块 */}
      <h2 className="mb-3 mt-8 text-sm font-bold text-muted">我的功能模块</h2>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {modules.map((m) => {
          const Icon = ICONS[m.icon] ?? null;
          return (
            <Link
              key={m.slug}
              href={m.href ?? `/admin/${m.slug}`}
              className="group rounded-2xl border border-black/5 bg-white p-5 shadow-sm transition hover:-translate-y-0.5 hover:border-sport/30 hover:shadow-lift"
            >
              <div className="flex items-center gap-3">
                <div className="flex h-11 w-11 items-center justify-center rounded-xl bg-sport/10 text-sport transition group-hover:bg-sport group-hover:text-white">
                  {Icon ? <Icon size={20} /> : null}
                </div>
                <div className="text-base font-bold">{m.label}</div>
              </div>
              <p className="mt-3 text-sm text-muted">{m.desc}</p>
            </Link>
          );
        })}
      </div>
    </div>
  );
}
