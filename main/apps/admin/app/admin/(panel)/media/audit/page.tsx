import { getAudit } from "@/lib/media/remote";
import { Panel, DataTable, Badge, AgentChip, LiveBadge } from "../MediaUI";

function actorTone(actor: string): "purple" | "blue" | "gray" {
  if (actor.startsWith("ai:")) return "purple";
  if (actor === "user") return "blue";
  return "gray";
}

export default async function AuditPage() {
  const { live, rows } = await getAudit();
  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={live} /><AgentChip name="QA Agent" /></div>
      <Panel title={`媒体审计日志 (${rows.length})`}>
        <DataTable
          head={["时间", "操作者", "动作", "对象", "详情"]}
          empty="还没有媒体审计记录"
          rows={rows.map((a) => [
            <span key="t" className="text-muted">{new Date(a.at).toLocaleString("zh-CN")}</span>,
            <Badge key="ac" label={a.actor} tone={actorTone(a.actor)} />,
            <span key="d" className="font-mono text-xs">{a.action}</span>,
            <span key="s" className="text-muted">{a.subjectType}<br /><span className="text-[11px]">{a.subjectId}</span></span>,
            a.detail,
          ])}
        />
      </Panel>
    </div>
  );
}
