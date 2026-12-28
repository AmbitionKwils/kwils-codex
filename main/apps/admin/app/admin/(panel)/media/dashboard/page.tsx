import { bytesText, durationText } from "@/lib/media/store";
import { getAIJobs, getDashboard, getRecordings, getReleaseEvidenceGate } from "@/lib/media/remote";
import { eventsConfigured } from "@/lib/media/media-health.mjs";
import { buildPreflightReport } from "@/lib/media/media-preflight.mjs";
import { Panel, DataTable, Badge, StatCard, Progress, AgentChip, LiveBadge, aiStateTone, AI_STATE_LABEL } from "../MediaUI";
import MediaHealthPanel from "../MediaHealthPanel";
import MediaPreflightPanel from "../MediaPreflightPanel";
import MediaReleaseEvidencePanel from "../MediaReleaseEvidencePanel";
import FieldQAEvidenceImportPanel from "../FieldQAEvidenceImportPanel";
import ProductionSmokeEvidenceImportPanel from "../ProductionSmokeEvidenceImportPanel";
import ProductionChainEvidencePanel from "../ProductionChainEvidencePanel";

export default async function MediaDashboardPage() {
  const [{ live, data: d }, jobs, recordings, gate] = await Promise.all([
    getDashboard(),
    getAIJobs(),
    getRecordings(),
    getReleaseEvidenceGate(),
  ]);
  const recentJobs = jobs.rows.slice(0, 4);
  const recentRecordings = recordings.rows.slice(0, 5);
  const anyLive = live || jobs.live || recordings.live;
  const eventsReady = eventsConfigured();
  const acceptedEvidence = gate.hasAccepted;
  const preflight = buildPreflightReport({ live: anyLive, eventsReady, dashboard: d, acceptedEvidence });
  const maxBar = Math.max(1, ...d.last7dRecordings);

  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={anyLive} /><AgentChip name="QA Agent" /></div>

      <MediaHealthPanel live={anyLive} eventsReady={eventsReady} dashboard={d} />
      <MediaPreflightPanel live={anyLive} eventsReady={eventsReady} dashboard={d} acceptedEvidence={acceptedEvidence} />
      <MediaReleaseEvidencePanel preflight={preflight} environment={anyLive ? "production/live-node" : "demo-fallback"} acceptedEvidence={acceptedEvidence} />
      <ProductionSmokeEvidenceImportPanel />
      <ProductionChainEvidencePanel />
      <FieldQAEvidenceImportPanel />

      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <StatCard label="媒体资产" value={`${d.totalAssets}`} sub={`${d.totalDurationHours} 小时`} tone="text-sport" />
        <StatCard label="进行中上传" value={`${d.activeUploads}`} tone="text-blue-600" />
        <StatCard label="进行中 AI" value={`${d.activeAIJobs}`} tone="text-pulse" />
        <StatCard label="失败任务" value={`${d.failedJobs}`} tone="text-red-600" />
        <StatCard label="存储占用" value={bytesText(d.storageBytes)} />
        <StatCard label="AI 成本(估)" value={`¥${d.estimatedAICost}`} />
      </div>

      <Panel title="近 7 天录像量">
        <div className="flex h-28 items-end gap-2">
          {d.last7dRecordings.map((v, i) => (
            <div key={i} className="flex flex-1 flex-col items-center gap-1">
              <div className="w-full rounded-t bg-sport/70" style={{ height: `${(v / maxBar) * 100}%` }} />
              <span className="text-[10px] text-muted">{v}</span>
            </div>
          ))}
        </div>
      </Panel>

      <Panel title="最近 AI 任务">
        <DataTable
          head={["任务", "资产", "执行", "状态", "进度"]}
          rows={recentJobs.map((j) => [
            <span key="t" className="font-semibold">{j.typeLabel}</span>,
            j.assetTitle,
            <Badge key="l" label={j.executedLocally ? "本地" : "云端"} tone={j.executedLocally ? "green" : "blue"} />,
            <Badge key="s" label={AI_STATE_LABEL[j.state]} tone={aiStateTone(j.state)} />,
            <Progress key="p" value={j.progress} />,
          ])}
        />
      </Panel>

      <Panel title="最近录像">
        <DataTable
          head={["标题", "用户", "球场", "时长", "状态"]}
          rows={recentRecordings.map((r) => [
            <span key="t" className="font-semibold">{r.title}</span>,
            r.userNickname, r.courtName, durationText(r.durationSeconds), r.state,
          ])}
        />
      </Panel>
    </div>
  );
}
