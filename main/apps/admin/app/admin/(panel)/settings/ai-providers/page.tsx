import { requireRoles } from "@/lib/admin/session";
import { Server } from "lucide-react";
import AIProvidersClient from "./AIProvidersClient";

export const metadata = { title: "AI Provider · Kwils 后台" };

export default async function AIProvidersPage() {
  await requireRoles([]); // 仅 super_admin

  return (
    <div className="mx-auto max-w-5xl">
      <div className="mb-6 flex items-start gap-4">
        <div className="flex h-12 w-12 items-center justify-center rounded-2xl bg-sport/10 text-sport"><Server size={24} /></div>
        <div>
          <div className="text-xs text-muted">系统</div>
          <h1 className="text-2xl font-black">AI Provider 配置</h1>
          <p className="mt-1 text-sm text-muted">配置 OpenAI / Claude / DeepSeek / 通义 / Gemini / Ollama / 自定义等模型服务商。API Key 仅显示前后 4 位。</p>
        </div>
      </div>
      <AIProvidersClient />
    </div>
  );
}
