import { mediaModels } from "@/lib/media/store";
import { Panel, DataTable, Badge, AgentChip } from "../MediaUI";

export default function ModelsPage() {
  return (
    <div className="space-y-5">
      <div className="flex justify-end"><AgentChip name="QA Agent" /></div>
      <Panel title={`模型管理 (${mediaModels.length})`}>
        <DataTable
          head={["模型", "Provider", "版本", "视觉", "视频", "状态"]}
          rows={mediaModels.map((m) => [
            <div key="m"><span className="font-semibold">{m.displayName}</span><br /><span className="text-[11px] text-muted">{m.modelName}</span></div>,
            m.providerId, m.version,
            m.supportsVision ? "✓" : "—",
            m.supportsVideo ? "✓" : "—",
            <Badge key="s" label={m.enabled ? "启用" : "停用"} tone={m.enabled ? "green" : "gray"} />,
          ])}
        />
      </Panel>
    </div>
  );
}
