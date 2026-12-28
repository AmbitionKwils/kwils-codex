import { captureModeText, durationText } from "@/lib/media/store";
import { getRecordings } from "@/lib/media/remote";
import { Panel, DataTable, AgentChip, LiveBadge } from "../MediaUI";

export default async function RecordingsPage() {
  const { live, rows } = await getRecordings();
  return (
    <div className="space-y-5">
      <div className="flex items-center justify-between"><LiveBadge live={live} /><AgentChip name="Capture Agent" /></div>
      <Panel title={`录像记录 (${rows.length})`}>
        <DataTable
          head={["标题", "用户", "球场", "时长", "规格", "机位", "模式", "会话状态", "云端视频", "失败原因", "创建时间"]}
          empty="还没有录像记录"
          rows={rows.map((r) => [
            <span key="t" className="font-semibold">{r.title}</span>,
            r.userNickname,
            r.courtName,
            durationText(r.durationSeconds),
            `${r.resolution}${r.frameRate ? ` · ${r.frameRate}fps` : ""}`,
            r.activeSlotId ? `${r.activeSlotId}${r.cameraSlotIds.length > 1 ? ` / ${r.cameraSlotIds.length}机位` : ""}` : (r.cameraSlotIds.length ? `${r.cameraSlotIds.length}机位` : "—"),
            captureModeText(r.captureMode),
            r.state,
            // Field QA「上传可见/后台可见」核对点:云端视频 id 前缀能与 App 现场 QA
            // 摘要里的 remoteVideoId 互相印证;没有 id 就明说「未入云」,不冒充已上传。
            r.remoteVideoId
              ? <span key="rv" className="font-mono text-[11px] text-emerald-700">{r.remoteVideoId.slice(0, 8)}…</span>
              : <span key="rv" className="text-muted">未入云</span>,
            r.failureReason ?? "—",
            <span key="c" className="text-muted">{new Date(r.createdAt).toLocaleString("zh-CN")}</span>,
          ])}
        />
      </Panel>
    </div>
  );
}
