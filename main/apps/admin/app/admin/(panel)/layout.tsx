import type { Metadata } from "next";
import { requireSession } from "@/lib/admin/session";
import { visibleNav } from "@/lib/admin/nav";
import AdminShell from "./AdminShell";

export const metadata: Metadata = {
  title: "Kwils 管理后台",
  robots: { index: false, follow: false },
};

export default async function PanelLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  // 未登录在此服务端再兜底一次(中间件之外的纵深防御)
  const session = await requireSession();
  const nav = visibleNav(session.role);
  return (
    <AdminShell session={session} nav={nav}>
      {children}
    </AdminShell>
  );
}
