// 后台媒体实时事件的纯 reducer + 文案(可被 node --test 直接测)。
// UI(MediaLiveBanner)只负责 EventSource 连接 + 把事件投喂给这里;所有"该不该提示/提示什么"都在此。

export const initialLiveState = {
  status: "connecting", // connecting | live | reconnecting | unavailable
  pendingUpdates: 0,
  lastType: null,
  lastAt: null,
};

const UPDATE_TYPES = ["media_ai_job.updated", "media_asset.updated"];

/** 收到一个 SSE 事件后推进状态。event = { type, data, at }。 */
export function reduceMediaEvent(state, event) {
  if (!event || typeof event.type !== "string") return state;
  if (event.type === "heartbeat") {
    return { ...state, status: "live", lastAt: event.at ?? state.lastAt };
  }
  if (UPDATE_TYPES.includes(event.type)) {
    return {
      ...state,
      status: "live",
      pendingUpdates: state.pendingUpdates + 1,
      lastType: event.type,
      lastAt: event.at ?? state.lastAt,
    };
  }
  return state;
}

export function onOpen(state) {
  return { ...state, status: "live" };
}

export function onError(state) {
  // EventSource 会自动重连;标记为 reconnecting,不把已收到的 pending 清掉。
  return { ...state, status: "reconnecting" };
}

export function onUnavailable(state) {
  return { ...state, status: "unavailable" };
}

/** 用户点了刷新后:清空待处理计数(数据由 router.refresh() 重新拉取)。 */
export function onRefreshed(state) {
  return { ...state, pendingUpdates: 0 };
}

/** 顶部横幅文案:无需提示时返回 null(不假装实时,也不在无更新时打扰)。 */
export function bannerCopy(state) {
  if (state.status === "unavailable") {
    return { tone: "muted", text: "未连接实时事件流(后台演示数据下不可用)" };
  }
  if (state.status === "reconnecting") {
    return { tone: "warn", text: "实时连接中断,正在重连…" };
  }
  if (state.pendingUpdates > 0) {
    return { tone: "update", text: `有 ${state.pendingUpdates} 条新状态更新,点击刷新` };
  }
  // 已连接且无待更新:不打扰(不显示横幅,也不假装"实时数据")。
  return null;
}
