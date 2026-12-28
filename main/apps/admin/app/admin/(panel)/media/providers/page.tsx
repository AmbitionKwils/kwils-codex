import { mediaProviders } from "@/lib/media/store";
import { Panel, Badge, AgentChip } from "../MediaUI";

export default function ProvidersPage() {
  return (
    <div className="space-y-5">
      <div className="flex justify-end"><AgentChip name="QA Agent" /></div>
      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        {mediaProviders.map((p) => (
          <Panel key={p.providerId}>
            <div className="flex items-start justify-between">
              <div>
                <div className="flex items-center gap-2">
                  <h3 className="text-base font-bold">{p.providerName}</h3>
                  <Badge label={p.isLocalRuntime ? "本地运行时" : "云端"} tone={p.isLocalRuntime ? "green" : "blue"} />
                  {!p.enabled && <Badge label="停用" tone="gray" />}
                </div>
                <div className="mt-1 text-xs text-muted">{p.providerId} · {p.baseUrl}</div>
              </div>
            </div>
            <dl className="mt-4 grid grid-cols-2 gap-2 text-xs">
              <Field k="默认模型" v={p.defaultModel} />
              <Field k="API Key" v={p.apiKeyMasked ?? "(本地无需)"} />
              <Field k="视觉" v={p.supportsVision ? "支持" : "—"} />
              <Field k="视频" v={p.supportsVideo ? "支持" : "—"} />
              <Field k="备用 Provider" v={p.fallbackProviderId ?? "无"} />
            </dl>
          </Panel>
        ))}
      </div>
      <p className="text-xs text-muted">API Key 仅显示掩码;真实写入与连通性测试将接入服务端加密保存。</p>
    </div>
  );
}

function Field({ k, v }: { k: string; v: string }) {
  return (
    <div className="rounded-lg bg-fog px-3 py-2">
      <dt className="text-[11px] text-muted">{k}</dt>
      <dd className="font-semibold text-ink">{v}</dd>
    </div>
  );
}
