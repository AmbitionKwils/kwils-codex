"use client";

import { RefreshCw } from "lucide-react";
import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import {
  initialLiveState,
  reduceMediaEvent,
  onOpen,
  onError,
  onUnavailable,
  onRefreshed,
  bannerCopy,
} from "@/lib/media/media-events-client.mjs";

// 后台媒体实时横幅:经 /api/admin/media/events(同源 SSE 代理)接收事件,
// 有新状态时提示"点击刷新"(非假实时,数据仍由 router.refresh 重新拉取);断线显示重连。
export default function MediaLiveBanner() {
  const router = useRouter();
  const [state, setState] = useState(initialLiveState);

  useEffect(() => {
    let es: EventSource | null = null;
    let errorCount = 0;
    try {
      es = new EventSource("/api/admin/media/events");
    } catch {
      setState((s) => onUnavailable(s));
      return;
    }
    const onUpdate = (e: MessageEvent) => {
      let parsed: { type?: string; at?: string };
      try {
        parsed = JSON.parse(e.data);
      } catch {
        parsed = { type: (e as Event).type, at: new Date().toISOString() };
      }
      setState((s) => reduceMediaEvent(s, parsed));
    };
    es.addEventListener("open", () => {
      errorCount = 0;
      setState((s) => onOpen(s));
    });
    es.addEventListener("heartbeat", onUpdate as EventListener);
    es.addEventListener("media_ai_job.updated", onUpdate as EventListener);
    es.addEventListener("media_asset.updated", onUpdate as EventListener);
    es.onerror = () => {
      errorCount += 1;
      // 连续多次失败(如 503 未连接后端)→ 标记不可用;否则按重连处理。
      setState((s) => (errorCount >= 3 ? onUnavailable(s) : onError(s)));
    };
    return () => {
      es?.close();
    };
  }, []);

  const copy = bannerCopy(state);
  if (!copy) return null;

  const tone =
    copy.tone === "update"
      ? "border-sport/30 bg-sport/10 text-sport"
      : copy.tone === "warn"
      ? "border-amber-200 bg-amber-50 text-amber-700"
      : "border-black/10 bg-black/5 text-muted";

  const dot =
    state.status === "live" ? "bg-emerald-500" : state.status === "reconnecting" ? "bg-amber-500" : "bg-gray-400";

  return (
    <div className={`flex items-center justify-between gap-3 rounded-xl border px-3 py-2 text-xs font-medium ${tone}`}>
      <span className="inline-flex items-center gap-1.5">
        <span className={`h-2 w-2 rounded-full ${dot}`} />
        {copy.text}
      </span>
      {state.pendingUpdates > 0 && (
        <button
          onClick={() => {
            setState((s) => onRefreshed(s));
            router.refresh();
          }}
          className="inline-flex items-center gap-1 rounded-lg bg-sport px-2.5 py-1 font-semibold text-white transition hover:brightness-110"
        >
          <RefreshCw size={12} /> 刷新
        </button>
      )}
    </div>
  );
}
