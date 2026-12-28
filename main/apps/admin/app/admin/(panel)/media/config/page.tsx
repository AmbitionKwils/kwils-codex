import { Panel, Badge, AgentChip } from "../MediaUI";
import RuntimeReadinessPanel from "../RuntimeReadinessPanel";

const RECORD_PRESETS = [
  { name: "标准 1080p30", res: "1080p", fps: 30, bitrate: "8 Mbps", note: "默认录制规格" },
  { name: "高帧 1080p60", res: "1080p", fps: 60, bitrate: "14 Mbps", note: "快速回合 / 慢动作" },
  { name: "省空间 720p30", res: "720p", fps: 30, bitrate: "5 Mbps", note: "长时间训练" },
];

const EDIT_TEMPLATES = [
  { name: "高光集锦", desc: "AI 高光候选自动拼接 + 尾板", ratio: "16:9" },
  { name: "竖屏分享", desc: "单回合 9:16 + 字幕安全区", ratio: "9:16" },
  { name: "训练复盘", desc: "回合切分 + 运动数据叠加", ratio: "16:9" },
];

export default function ConfigPage() {
  return (
    <div className="space-y-5">
      <div className="flex justify-end"><AgentChip name="Editor Agent" /></div>

      {/* 运行环境与发布预检:一眼看懂为什么还是演示数据、下一步配什么 */}
      <RuntimeReadinessPanel />

      <Panel title="录制模式模板">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          {RECORD_PRESETS.map((p) => (
            <div key={p.name} className="rounded-xl border border-black/5 bg-fog p-4">
              <div className="text-sm font-bold">{p.name}</div>
              <div className="mt-1 text-xs text-muted">{p.res} · {p.fps}fps · {p.bitrate}</div>
              <div className="mt-2 text-[11px] text-muted">{p.note}</div>
            </div>
          ))}
        </div>
      </Panel>

      <Panel title="剪辑模板">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          {EDIT_TEMPLATES.map((t) => (
            <div key={t.name} className="rounded-xl border border-black/5 bg-fog p-4">
              <div className="flex items-center gap-2">
                <div className="text-sm font-bold">{t.name}</div>
                <Badge label={t.ratio} tone="blue" />
              </div>
              <div className="mt-2 text-xs text-muted">{t.desc}</div>
            </div>
          ))}
        </div>
      </Panel>

      <Panel title="存储与配额">
        <div className="grid grid-cols-2 gap-3 text-sm sm:grid-cols-4">
          <Cfg k="每用户免费空间" v="2 GB" />
          <Cfg k="单文件上限" v="512 MB" />
          <Cfg k="分片大小" v="4 MB" />
          <Cfg k="资讯缓存 TTL" v="5 分钟" />
        </div>
      </Panel>

      <p className="text-xs text-muted">以上为 mock 配置展示;真实化时接 server 端 env / 媒体配置表,支持在线编辑与下发。</p>
    </div>
  );
}

function Cfg({ k, v }: { k: string; v: string }) {
  return (
    <div className="rounded-lg bg-fog px-3 py-2">
      <div className="text-[11px] text-muted">{k}</div>
      <div className="font-bold text-ink">{v}</div>
    </div>
  );
}
