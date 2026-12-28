import { getAIJobs } from "@/lib/media/remote";
import { Panel, DataTable, Badge, Progress, AgentChip, LiveBadge, aiStateTone, AI_STATE_LABEL } from "../MediaUI";
import JobActions from "../JobActions";
import MediaLiveBanner from "../MediaLiveBanner";

const ACTIVE = ["queued", "uploading_inputs", "processing", "waiting_model", "waiting_retry"];
const RETRYABLE = ["failed", "cancelled"];

export default async function AIJobsPage() {
  const { live, rows } = await getAIJobs();
  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={live} /><AgentChip name="Highlight Agent" /></div>
      <MediaLiveBanner />
      <Panel title={`AI 剪辑任务 (${rows.length})`}>
        <DataTable
          head={["任务", "资产", "Provider", "执行", "状态", "进度", "成本", "重试", "操作"]}
          empty="还没有 AI 任务"
          rows={rows.map((j) => [
            <span key="t" className="font-semibold">{j.typeLabel}</span>,
            j.assetTitle,
            <span key="p" className="text-muted">{j.providerId}<br /><span className="text-[11px]">{j.modelName}</span></span>,
            <Badge key="l" label={j.executedLocally ? "本地" : "云端"} tone={j.executedLocally ? "green" : "blue"} />,
            <div key="s">
              <Badge label={AI_STATE_LABEL[j.state]} tone={aiStateTone(j.state)} />
              {j.error && <div className="mt-1 text-[11px] text-red-600">{j.error}</div>}
            </div>,
            <Progress key="pr" value={j.progress} />,
            j.costEstimate > 0 ? `¥${j.costEstimate}` : "—",
            `${j.retryCount}`,
            <JobActions key="o" id={j.id} canRetry={RETRYABLE.includes(j.state)} canCancel={ACTIVE.includes(j.state)} />,
          ])}
        />
      </Panel>
    </div>
  );
}
