"use client";

import { useState } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { LogOut, Menu, X, LayoutDashboard } from "lucide-react";
import {
  NAV_GROUPS, ROLE_LABELS, type NavItem, type Role,
} from "@/lib/admin/nav";
import { ICONS } from "./icons";

interface Props {
  session: { email: string; name: string; role: Role };
  nav: NavItem[];
  children: React.ReactNode;
}

export default function AdminShell({ session, nav, children }: Props) {
  const pathname = usePathname();
  const [open, setOpen] = useState(false);

  async function logout() {
    await fetch("/api/admin/auth/logout", { method: "POST" });
    window.location.href = "/admin/login";
  }

  const groups = NAV_GROUPS.map((g) => ({
    group: g,
    items: nav.filter((n) => n.group === g),
  })).filter((g) => g.items.length > 0);

  return (
    <div className="min-h-screen bg-fog text-ink">
      {/* 侧边栏 */}
      <aside
        className={`fixed inset-y-0 left-0 z-40 w-64 transform bg-[linear-gradient(180deg,#111318_0%,#0B0D12_100%)] text-white transition-transform duration-200 lg:translate-x-0 ${
          open ? "translate-x-0" : "-translate-x-full"
        }`}
      >
        <div className="flex h-16 items-center gap-2 border-b border-white/10 px-5">
          <span className="text-xl font-black tracking-tight">Kwils</span>
          <span className="rounded-full bg-sport px-2 py-0.5 text-[10px] font-bold">ADMIN</span>
        </div>

        <nav className="h-[calc(100vh-4rem-5rem)] overflow-y-auto px-3 py-4">
          {groups.map(({ group, items }) => (
            <div key={group} className="mb-5">
              <div className="px-3 pb-2 text-[10px] font-bold uppercase tracking-wider text-white/35">
                {group}
              </div>
              <div className="space-y-1">
                {items.map((item) => {
                  const Icon = ICONS[item.icon] ?? LayoutDashboard;
                  const href = item.href ?? `/admin/${item.slug}`;
                  const active = pathname === href;
                  return (
                    <Link
                      key={item.slug}
                      href={href}
                      onClick={() => setOpen(false)}
                      className={`flex items-center gap-3 rounded-xl px-3 py-2.5 text-sm transition ${
                        active
                          ? "bg-sport/90 font-semibold text-white shadow-lg shadow-sport/30"
                          : "text-white/65 hover:bg-white/5 hover:text-white"
                      }`}
                    >
                      <Icon size={18} className="shrink-0" />
                      {item.label}
                    </Link>
                  );
                })}
              </div>
            </div>
          ))}
        </nav>

        {/* 用户 + 登出 */}
        <div className="absolute inset-x-0 bottom-0 h-20 border-t border-white/10 px-3 py-3">
          <div className="flex items-center gap-3 rounded-xl bg-white/5 px-3 py-2">
            <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-gradient-to-br from-sport to-mint text-sm font-bold text-white">
              {session.name.slice(0, 1)}
            </div>
            <div className="min-w-0 flex-1">
              <div className="truncate text-sm font-semibold">{session.name}</div>
              <div className="truncate text-[11px] text-white/45">{ROLE_LABELS[session.role]}</div>
            </div>
            <button
              onClick={logout}
              title="退出登录"
              className="rounded-lg p-2 text-white/50 transition hover:bg-white/10 hover:text-white"
            >
              <LogOut size={16} />
            </button>
          </div>
        </div>
      </aside>

      {/* 移动端遮罩 */}
      {open && (
        <div
          onClick={() => setOpen(false)}
          className="fixed inset-0 z-30 bg-black/40 lg:hidden"
        />
      )}

      {/* 主区 */}
      <div className="lg:pl-64">
        <header className="sticky top-0 z-20 flex h-16 items-center justify-between border-b border-black/5 bg-white/80 px-5 backdrop-blur lg:px-8">
          <button onClick={() => setOpen(true)} className="rounded-lg p-2 text-ink lg:hidden">
            {open ? <X size={20} /> : <Menu size={20} />}
          </button>
          <div className="hidden text-sm text-muted lg:block">Kwils 运营管理后台</div>
          <div className="flex items-center gap-2 text-sm">
            <span className="rounded-full bg-sport/10 px-3 py-1 font-semibold text-sport">
              {ROLE_LABELS[session.role]}
            </span>
          </div>
        </header>
        <main className="px-5 py-6 lg:px-8 lg:py-8">{children}</main>
      </div>
    </div>
  );
}
