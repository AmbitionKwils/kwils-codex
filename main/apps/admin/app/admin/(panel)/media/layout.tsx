import { requireSession } from "@/lib/admin/session";
import { Film } from "lucide-react";
import MediaNav from "./MediaNav";

export const metadata = { title: "媒体控制台 · Kwils 后台" };

export default async function MediaLayout({ children }: { children: React.ReactNode }) {
  await requireSession();
  return (
    <div className="mx-auto max-w-6xl">
      <div className="mb-6 flex items-start gap-4">
        <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-sport/10 text-sport">
          <Film size={24} />
        </div>
        <div>
          <div className="text-xs text-muted">媒体</div>
          <h1 className="text-2xl font-black">媒体控制台</h1>
          <p className="mt-1 text-sm text-muted">录像 / 资产 / AI 任务 / 导出 / Provider / 模型 / 审计全链路。配置后读取真实后端，未连接时自动回退演示数据。</p>
        </div>
      </div>
      <MediaNav />
      {children}
    </div>
  );
}
