import { getAIJobs } from "@/lib/media/remote";
import { Panel, DataTable, Badge, AgentChip, LiveBadge } from "../MediaUI";
import JobActions from "../JobActions";
import MediaLiveBanner from "../MediaLiveBanner";

export default async function FailedJobsPage() {
  const { live, rows } = await getAIJobs();
  const jobs = rows.filter((j) => j.state === "failed");
  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={live} /><AgentChip name="QA Agent" /></div>
      <MediaLiveBanner />
      <Panel title={`失败任务工作台 (${jobs.length})`}>
        <DataTable
          head={["任务", "资产", "Provider", "重试", "失败原因", "操作"]}
          empty="没有失败任务"
          rows={jobs.map((j) => [
            <span key="t" className="font-semibold">{j.typeLabel}</span>,
            j.assetTitle, j.providerId, `${j.retryCount}`,
            <span key="e" className="text-red-600">{j.error}</span>,
            <JobActions key="o" id={j.id} canRetry canCancel={false} />,
          ])}
        />
      </Panel>
      <p className="text-xs text-muted">重试 / 取消操作走媒体任务队列状态;连接真实后端时失败原因来自 App 同步或服务端 AI job。</p>
    </div>
  );
}
