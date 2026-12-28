// 媒体控制台真实数据的纯映射 + 回退逻辑(从 remote.ts 抽出,可被 node --test 直接 smoke 测试)。
// remote.ts 负责 fetch,这里只做"行 → 视图模型"与"后端不可用 → 回退 mock"的纯函数,便于断言。

export const JOB_LABEL = {
  quality_score: "画质评分", court_detect: "球场识别", highlight_local: "本地高光候选", cover_frame: "封面帧建议",
  rally_segment: "回合切分", shuttle_track: "羽球追踪", highlight_cloud: "高光提炼", auto_cover: "自动封面",
  title_suggest: "标题建议", caption_suggest: "文案建议", multi_angle: "多机位重构", reel_generate: "回放生成",
};

export const RETRYABLE_JOB_STATES = ["failed", "cancelled"];
export const ACTIVE_JOB_STATES = ["queued", "uploading_inputs", "processing", "waiting_model", "waiting_retry"];

// 后端未连接(缺 env)时运维操作的明确文案 —— 绝不假装执行成功。
export const JOB_ACTION_UNAVAILABLE_MESSAGE =
  "后台未连接真实媒体后端(缺少 Node API Base / 后台内部令牌),演示数据下不支持运维操作。";

/** 任务状态 → 可执行的运维操作(供 retry/cancel 操作区渲染)。 */
export function jobActionAvailability(state) {
  return {
    canRetry: RETRYABLE_JOB_STATES.includes(state),
    canCancel: ACTIVE_JOB_STATES.includes(state),
  };
}

export function parseSlotIds(value) {
  if (!value) return [];
  try {
    const parsed = JSON.parse(value);
    return Array.isArray(parsed) ? parsed.filter((x) => typeof x === "string") : [];
  } catch {
    return [];
  }
}

export function mapAssetRow(r) {
  return {
    id: r.id, title: r.title, courtName: r.court_name, ownerNickname: r.owner_nickname ?? r.user_id,
    durationSeconds: r.duration_seconds,
    resolution: r.resolution, frameRate: r.frame_rate, sessionState: r.session_state,
    cameraSlotIds: parseSlotIds(r.camera_slot_ids), activeSlotId: r.active_slot_id,
    captureMode: r.capture_mode, failureReason: r.failure_reason,
    byteSize: r.byte_size,
    uploadState: r.upload_state, aiState: r.ai_state ?? null,
    highlightCount: r.highlight_count, derivedCount: 0,
    remoteVideoId: r.remote_video_id ?? null,
    createdAt: r.created_at,
  };
}

/** 录像页:从资产视图模型派生录像行 —— 保留真实分辨率/会话态,绝不退回固定 1080p。 */
export function mapRecordingFromAsset(r) {
  const derivedState = r.sessionState ?? (r.uploadState === "completed" ? "uploaded" : r.uploadState);
  return {
    id: r.id, userId: r.ownerNickname, userNickname: r.ownerNickname,
    title: r.title, courtName: r.courtName, durationSeconds: r.durationSeconds,
    resolution: r.resolution ?? "未知", frameRate: r.frameRate,
    sessionState: derivedState, cameraSlotIds: r.cameraSlotIds, activeSlotId: r.activeSlotId,
    captureMode: r.captureMode, failureReason: r.failureReason,
    remoteVideoId: r.remoteVideoId ?? null,
    createdAt: r.createdAt,
    state: derivedState,
  };
}

export function mapJobRow(r) {
  return {
    id: r.id, type: r.type, typeLabel: JOB_LABEL[r.type] ?? r.type,
    assetTitle: r.asset_title ?? r.asset_id ?? "—", ownerNickname: r.owner_nickname ?? r.user_id,
    providerId: r.provider_id ?? "—", modelName: r.model_name ?? "—",
    executedLocally: !!r.executed_locally, state: r.state,
    progress: r.progress, costEstimate: r.cost_estimate, retryCount: r.retry_count,
    error: r.error, createdAt: r.created_at,
  };
}

export function mapExportRow(r) {
  return {
    id: r.id, timelineName: r.timeline_name || "时间线", ownerNickname: r.owner_nickname ?? r.user_id,
    preset: r.preset || "默认", aspectRatio: r.aspect_ratio || "16:9", state: r.state,
    progress: r.progress, outputSizeBytes: r.output_size_bytes, error: r.error ?? null, createdAt: r.created_at,
  };
}

export function mapAuditRow(r) {
  return {
    id: r.id, at: r.at, actor: r.actor, action: r.action,
    subjectType: r.subject_type, subjectId: r.subject_id, detail: r.detail,
  };
}

/** 列表型回退:后端不可用(real 为 null)→ live:false + mock;绝不把 mock 假装成 live。 */
export function resolveList(real, listKey, mapFn, mockRows) {
  if (!real) return { live: false, rows: mockRows };
  return { live: true, rows: (real[listKey] ?? []).map(mapFn) };
}
