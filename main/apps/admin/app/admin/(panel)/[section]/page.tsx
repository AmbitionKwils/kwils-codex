import { notFound } from "next/navigation";
import type { Metadata } from "next";
import { requireRoles } from "@/lib/admin/session";
import { findNav, ROLE_LABELS } from "@/lib/admin/nav";
import { ICONS } from "../icons";
import ResourceView from "./ResourceView";
import ReleaseCheckGate from "./ReleaseCheckGate";
import ReleaseCheckPanel from "./ReleaseCheckPanel";
import ReleaseCockpitPanel from "./ReleaseCockpitPanel";
import GoalProgressPanel from "./GoalProgressPanel";

export async function generateMetadata({
  params,
}: {
  params: Promise<{ section: string }>;
}): Promise<Metadata> {
  const { section } = await params;
  const item = findNav(section);
  return { title: item ? `${item.label} · Kwils 后台` : "Kwils 后台" };
}

export default async function SectionPage({
  params,
}: {
  params: Promise<{ section: string }>;
}) {
  const { section } = await params;
  const item = findNav(section);
  // dashboard 与有固定 href 的设置页各有专属路由,不走通用资源页
  if (!item || item.slug === "dashboard" || item.href) notFound();

  // 角色守卫:super_admin 放行;其余按 item.roles,无权限自动跳 dashboard
  await requireRoles(item.roles);

  const Icon = ICONS[item.icon] ?? null;
  const audience = item.roles.map((r) => ROLE_LABELS[r]);

  return (
    <div className="mx-auto max-w-6xl">
      {/* 头部 */}
      <div className="mb-6 flex items-start gap-4">
        <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-sport/10 text-sport">
          {Icon ? <Icon size={24} /> : null}
        </div>
        <div className="flex-1">
          <div className="text-xs text-muted">概览 / {item.group}</div>
          <h1 className="text-2xl font-black">{item.label}</h1>
          <p className="mt-1 text-sm text-muted">{item.desc}</p>
        </div>
      </div>

      {/* 权限说明 */}
      <div className="mb-6 flex flex-wrap items-center gap-2 rounded-xl border border-black/5 bg-white px-4 py-3 text-sm shadow-sm">
        <span className="text-muted">可访问角色:</span>
        <span className="rounded-full bg-pulse/10 px-2.5 py-0.5 text-xs font-semibold text-pulse">超级管理员</span>
        {audience.map((a) => (
          <span key={a} className="rounded-full bg-sport/10 px-2.5 py-0.5 text-xs font-semibold text-sport">
            {a}
          </span>
        ))}
        <span className="ml-auto font-mono text-xs text-muted">/admin/{item.slug}</span>
      </div>

      {/* 总目标进度:只读展示,不参与发布门禁计算 */}
      {item.slug === "release-check" ? <GoalProgressPanel /> : null}

      {/* 发布检查页:发布证据 accepted 门禁项 + 整页结论(服务端取真值) */}
      {item.slug === "release-check" ? <ReleaseCheckGate /> : null}

      {/* 发布操作台:剩余阻塞 / 7 项真机证据 / 生产 smoke / 源码基线 一屏聚合(只读) */}
      {item.slug === "release-check" ? <ReleaseCockpitPanel /> : null}

      {/* 发布检查单项走真实持久化 + 审计历史面板;其它页用通用资源表格 */}
      {item.slug === "release-check" ? <ReleaseCheckPanel /> : <ResourceView slug={item.slug} />}
    </div>
  );
}
