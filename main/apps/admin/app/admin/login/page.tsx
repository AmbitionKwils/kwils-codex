import type { Metadata } from "next";
import { DEV_ACCOUNTS } from "@/lib/admin/accounts";
import LoginForm from "./LoginForm";

export const metadata: Metadata = {
  title: "Kwils 后台登录",
  robots: { index: false, follow: false },
};

export default async function AdminLoginPage({
  searchParams,
}: {
  searchParams: Promise<{ next?: string }>;
}) {
  const { next } = await searchParams;
  const target = next && next.startsWith("/admin") ? next : "/admin/dashboard";
  const devAccounts = process.env.NODE_ENV === "production"
    ? []
    : DEV_ACCOUNTS.map(({ email, role }) => ({ email, role }));

  return (
    <main className="relative flex min-h-screen items-center justify-center overflow-hidden bg-[radial-gradient(120%_120%_at_50%_0%,#111318_0%,#080A0F_55%,#05060A_100%)] px-5 py-12">
      {/* 球场线纹理背景 */}
      <div className="pointer-events-none absolute inset-0 bg-court-lines bg-[length:46px_46px] opacity-[0.18]" />
      <div className="pointer-events-none absolute -left-24 top-10 h-72 w-72 rounded-full bg-sport/20 blur-[120px]" />
      <div className="pointer-events-none absolute -right-24 bottom-10 h-72 w-72 rounded-full bg-mint/20 blur-[120px]" />
      <div className="relative z-10">
        <LoginForm next={target} devAccounts={devAccounts} />
      </div>
    </main>
  );
}
