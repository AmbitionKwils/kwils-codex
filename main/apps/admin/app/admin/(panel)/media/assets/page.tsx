import { bytesText, durationText } from "@/lib/media/store";
import { getAssets } from "@/lib/media/remote";
import { Panel, DataTable, Badge, AgentChip, LiveBadge, aiStateTone, AI_STATE_LABEL, UPLOAD_STATE_LABEL } from "../MediaUI";

export default async function AssetsPage() {
  const { live, rows } = await getAssets();
  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={live} /><AgentChip name="Highlight Agent" /></div>
      <Panel title={`媒体资产 (${rows.length})`}>
        <DataTable
          head={["标题", "归属", "时长", "大小", "上传", "AI", "高光", "派生件"]}
          empty="还没有媒体资产"
          rows={rows.map((a) => [
            <span key="t" className="font-semibold">{a.title}</span>,
            a.ownerNickname,
            durationText(a.durationSeconds),
            bytesText(a.byteSize),
            <Badge key="u" label={UPLOAD_STATE_LABEL[a.uploadState]} tone={a.uploadState === "completed" ? "green" : a.uploadState === "failed" ? "red" : "blue"} />,
            a.aiState ? <Badge key="ai" label={AI_STATE_LABEL[a.aiState]} tone={aiStateTone(a.aiState)} /> : <span key="ai" className="text-muted">—</span>,
            `${a.highlightCount}`,
            `${a.derivedCount}`,
          ])}
        />
      </Panel>
    </div>
  );
}
