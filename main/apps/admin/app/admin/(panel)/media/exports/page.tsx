import { bytesText } from "@/lib/media/store";
import { getExports } from "@/lib/media/remote";
import { Panel, DataTable, Badge, Progress, AgentChip, LiveBadge } from "../MediaUI";

const STATE_LABEL: Record<string, string> = { queued: "排队中", rendering: "渲染中", writing: "写文件", completed: "已完成", failed: "失败", cancelled: "已取消" };

export default async function ExportsPage() {
  const { live, rows } = await getExports();
  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={live} /><AgentChip name="Export Agent" /></div>
      <Panel title={`导出任务 (${rows.length})`}>
        <DataTable
          head={["时间线", "归属", "预设", "比例", "状态", "进度", "输出大小"]}
          empty="还没有导出任务"
          rows={rows.map((e) => [
            <span key="t" className="font-semibold">{e.timelineName}</span>,
            e.ownerNickname, e.preset, e.aspectRatio,
            <Badge key="s" label={STATE_LABEL[e.state]} tone={e.state === "completed" ? "green" : e.state === "failed" ? "red" : "blue"} />,
            <Progress key="p" value={e.progress} />,
            bytesText(e.outputSizeBytes),
          ])}
        />
      </Panel>
    </div>
  );
}
