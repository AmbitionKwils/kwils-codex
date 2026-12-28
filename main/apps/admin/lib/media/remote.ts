// 后台媒体真实数据源:server-side 调 Node 后端 /admin/media/*(x-admin-token)。
// 未配置 env 或请求失败时,优雅回退到 mock(见 store.ts),后台始终可用。
//
// 需要的环境变量(在 apps/admin 部署处设置):
//   KWILS_API_BASE_URL        = https://api.kwils.cn
//   KWILS_NODE_API_BASE       = https://api.kwils.cn (兼容旧部署)
//   KWILS_ADMIN_INTERNAL_TOKEN = <与 Node 端同一个内部令牌>

import type { MediaDashboard, MediaAsset, MediaAIJob, MediaAudit, MediaExportTask, MediaRecording } from "./types";
import { mediaDashboard, mediaAssets, mediaAIJobs, mediaAudits, mediaExports, mediaRecordings } from "./store";
import {
  JOB_ACTION_UNAVAILABLE_MESSAGE,
  mapAssetRow, mapAuditRow, mapExportRow, mapJobRow, mapRecordingFromAsset, resolveList,
} from "./remote-map.mjs";

const BASE = (process.env.KWILS_API_BASE_URL || process.env.KWILS_NODE_API_BASE || "").trim().replace(/\/$/, "");
const TOKEN = process.env.KWILS_ADMIN_INTERNAL_TOKEN?.trim();

async function node<T>(path: string): Promise<T | null> {
  if (!BASE || !TOKEN) return null;
  try {
    const res = await fetch(`${BASE}${path}`, { headers: { "x-admin-token": TOKEN }, cache: "no-store" });
    if (!res.ok) return null;
    return ((await res.json()) as { data: T }).data;
  } catch {
    return null;
  }
}

type AssetRow = { id: string; title: string; court_name: string; user_id: string; owner_nickname: string | null; duration_seconds: number; resolution: string | null; frame_rate: number | null; session_state: string | null; camera_slot_ids: string | null; active_slot_id: string | null; capture_mode: string | null; failure_reason: string | null; byte_size: number; upload_state: string; ai_state: string | null; highlight_count: number; remote_video_id: string | null; created_at: string };
type JobRow = { id: string; type: string; asset_id: string | null; asset_title: string | null; user_id: string; owner_nickname: string | null; provider_id: string | null; model_name: string | null; executed_locally: number; state: string; progress: number; cost_estimate: number; retry_count: number; error: string | null; created_at: string };
type ExportRow = { id: string; timeline_name: string; owner_nickname: string | null; user_id: string; preset: string; aspect_ratio: string; state: string; progress: number; output_size_bytes: number | null; error?: string | null; created_at: string };
type AuditRow = { id: string; at: string; actor: string; action: string; subject_type: string; subject_id: string; detail: string };

export async function getDashboard(): Promise<{ live: boolean; data: MediaDashboard }> {
  const real = await node<Partial<MediaDashboard>>("/admin/media/dashboard");
  if (!real) return { live: false, data: mediaDashboard() };
  return { live: true, data: { ...mediaDashboard(), ...real } };
}

export async function getAssets(): Promise<{ live: boolean; rows: MediaAsset[] }> {
  const real = await node<{ assets: AssetRow[] }>("/admin/media/assets");
  return resolveList(real, "assets", mapAssetRow, mediaAssets) as { live: boolean; rows: MediaAsset[] };
}

export async function getRecordings(): Promise<{ live: boolean; rows: MediaRecording[] }> {
  const { live, rows } = await getAssets();
  if (!live) return { live: false, rows: mediaRecordings };
  return { live: true, rows: rows.map(mapRecordingFromAsset) as MediaRecording[] };
}

export async function getAIJobs(): Promise<{ live: boolean; rows: MediaAIJob[] }> {
  const real = await node<{ jobs: JobRow[] }>("/admin/media/ai-jobs");
  return resolveList(real, "jobs", mapJobRow, mediaAIJobs) as { live: boolean; rows: MediaAIJob[] };
}

export async function getExports(): Promise<{ live: boolean; rows: MediaExportTask[] }> {
  const real = await node<{ exports: ExportRow[] }>("/admin/media/exports");
  return resolveList(real, "exports", mapExportRow, mediaExports) as { live: boolean; rows: MediaExportTask[] };
}

export async function getAudit(): Promise<{ live: boolean; rows: MediaAudit[] }> {
  const real = await node<{ audit: AuditRow[] }>("/admin/media/audit");
  return resolveList(real, "audit", mapAuditRow, mediaAudits) as { live: boolean; rows: MediaAudit[] };
}

/// 后台 AI 任务运维:对真实 Node 后端 PATCH retry/cancel。未连后端时返回明确错误(不假装成功)。
export async function patchMediaJob(id: string, action: "retry" | "cancel"): Promise<{ ok: boolean; status: number; message?: string; job?: unknown }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: JOB_ACTION_UNAVAILABLE_MESSAGE };
  }
  try {
    const res = await fetch(`${BASE}/admin/media/ai-jobs/${encodeURIComponent(id)}`, {
      method: "PATCH",
      headers: { "x-admin-token": TOKEN, "Content-Type": "application/json" },
      body: JSON.stringify({ action }),
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { job?: unknown } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `操作失败(${res.status})` };
    }
    return { ok: true, status: res.status, job: json?.data?.job };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}

// ── 发布证据归档:把脱敏证据 POST 到真实 Node 后端,落 SQLite(非浏览器 localStorage)──
export type ReleaseEvidenceArchiveInput = {
  operator?: string;
  environment?: string;
  conclusion: "READY" | "READY_WITH_WARNINGS" | "BLOCKED";
  ready?: boolean;
  blockers?: string[];
  warnings?: string[];
  evidenceText: string;
};

export type ReleaseReviewDecision = "pending" | "accepted" | "rejected" | "needs_changes";

export type ReleaseEvidenceArchiveRow = {
  id: string;
  archived_at: string;
  operator: string;
  environment: string;
  conclusion: string;
  ready: number;
  blocker_count: number;
  warning_count: number;
  evidence_text: string;
  summary_json: string;
  reviewer: string;
  review_decision: ReleaseReviewDecision;
  review_note: string;
  reviewed_at: string;
};

export type ReleaseEvidenceReviewInput = {
  reviewer: string;
  decision: ReleaseReviewDecision;
  note?: string;
};

export type ReleaseEvidenceReviewRow = {
  id: string;
  evidence_id: string;
  reviewer: string;
  decision: ReleaseReviewDecision;
  note: string;
  created_at: string;
};

const ARCHIVE_UNAVAILABLE_MESSAGE =
  "媒体后端未配置(缺 KWILS_API_BASE_URL / ADMIN_INTERNAL_TOKEN),当前只能本机草稿,无法归档。";

export async function archiveReleaseEvidence(
  input: ReleaseEvidenceArchiveInput
): Promise<{ ok: boolean; status: number; message?: string; archive?: ReleaseEvidenceArchiveRow }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: ARCHIVE_UNAVAILABLE_MESSAGE };
  }
  try {
    const res = await fetch(`${BASE}/admin/media/release-evidence`, {
      method: "POST",
      headers: { "x-admin-token": TOKEN, "Content-Type": "application/json" },
      body: JSON.stringify(input),
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { archive?: ReleaseEvidenceArchiveRow } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `归档失败(${res.status})` };
    }
    return { ok: true, status: res.status, archive: json?.data?.archive };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}

export async function reviewReleaseEvidence(
  id: string,
  input: ReleaseEvidenceReviewInput
): Promise<{ ok: boolean; status: number; message?: string; archive?: ReleaseEvidenceArchiveRow }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: ARCHIVE_UNAVAILABLE_MESSAGE };
  }
  try {
    const res = await fetch(`${BASE}/admin/media/release-evidence/${encodeURIComponent(id)}/review`, {
      method: "PATCH",
      headers: { "x-admin-token": TOKEN, "Content-Type": "application/json" },
      body: JSON.stringify(input),
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { archive?: ReleaseEvidenceArchiveRow } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `审批失败(${res.status})` };
    }
    return { ok: true, status: res.status, archive: json?.data?.archive };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}

export async function listReleaseEvidence(): Promise<{ live: boolean; rows: ReleaseEvidenceArchiveRow[] }> {
  const real = await node<{ archives: ReleaseEvidenceArchiveRow[] }>("/admin/media/release-evidence");
  if (!real) return { live: false, rows: [] };
  return { live: true, rows: real.archives ?? [] };
}

export async function listReleaseEvidenceReviews(
  id: string
): Promise<{ ok: boolean; status: number; message?: string; reviews?: ReleaseEvidenceReviewRow[] }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: ARCHIVE_UNAVAILABLE_MESSAGE };
  }
  try {
    const res = await fetch(`${BASE}/admin/media/release-evidence/${encodeURIComponent(id)}/reviews`, {
      headers: { "x-admin-token": TOKEN },
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { reviews?: ReleaseEvidenceReviewRow[] } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `读取失败(${res.status})` };
    }
    return { ok: true, status: res.status, reviews: json?.data?.reviews ?? [] };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}

// 发布门禁前置:是否存在被接受(accepted)的发布证据。后端未配置时诚实返回未满足。
export async function getReleaseEvidenceGate(): Promise<{ live: boolean; hasAccepted: boolean; acceptedCount: number }> {
  const real = await node<{ acceptedCount?: number; hasAccepted?: boolean }>("/admin/media/release-evidence-gate");
  if (!real) return { live: false, hasAccepted: false, acceptedCount: 0 };
  return { live: true, hasAccepted: Boolean(real.hasAccepted), acceptedCount: Number(real.acceptedCount ?? 0) };
}

// 运行环境探活:Admin → Node /admin/runtime/health。返回非敏感布尔/数字;未配置或不可达时 live=false。
export async function getRuntimeHealth(): Promise<{
  live: boolean;
  baseConfigured: boolean;
  baseHost: string;
  tokenConfigured: boolean;
  ossConfigured: boolean | null;
  storageQuotaBytes: number | null;
}> {
  const baseConfigured = Boolean(BASE);
  const tokenConfigured = Boolean(TOKEN);
  let baseHost = "";
  if (BASE) {
    try { baseHost = new URL(BASE).host; } catch { baseHost = "(已配置)"; }
  }
  const real = await node<{ ok?: boolean; oss?: { configured?: boolean }; storageQuotaBytes?: number }>("/admin/runtime/health");
  if (!real) {
    return { live: false, baseConfigured, baseHost, tokenConfigured, ossConfigured: null, storageQuotaBytes: null };
  }
  return {
    live: true,
    baseConfigured,
    baseHost,
    tokenConfigured,
    ossConfigured: Boolean(real.oss?.configured),
    storageQuotaBytes: typeof real.storageQuotaBytes === "number" ? real.storageQuotaBytes : null,
  };
}

// 直播中继生产可用性诊断(token 仅服务端)。后端未配置/不可达 → live=false 诚实降级。
export type LiveRelayReadiness = {
  live: boolean;
  rtmpHostConfiguredExplicitly: boolean;
  publicRtmpHostDisplay: string;
  usesDefaultRtmpHost: boolean;
  ingestRouteAvailable: boolean;
  restreamRouteAvailable: boolean;
  dvrHookRouteAvailable: boolean;
  storageConfigured: boolean;
  overall: "READY" | "WARN" | "BLOCKED";
  blockers: string[];
  warnings: string[];
  nextSteps: string[];
};

export async function getLiveRelayReadiness(): Promise<LiveRelayReadiness> {
  const real = await node<Omit<LiveRelayReadiness, "live">>("/admin/live/readiness");
  if (!real) {
    return {
      live: false,
      rtmpHostConfiguredExplicitly: false, publicRtmpHostDisplay: "", usesDefaultRtmpHost: false,
      ingestRouteAvailable: false, restreamRouteAvailable: false, dvrHookRouteAvailable: false,
      storageConfigured: false, overall: "BLOCKED", blockers: [], warnings: [], nextSteps: [],
    };
  }
  return { live: true, ...real };
}

// ── Release Check 单项:真实后端读取 / 更新 / 审计历史(token 仅服务端)──────
export type ReleaseCheckItem = {
  id: string;
  area?: string;
  check?: string;
  priority?: string;
  status?: string;
  owner?: string;
  evidence?: string;
  notes?: string;
  updated_by?: string;
  updated_at?: string;
  [key: string]: unknown;
};

export type ReleaseCheckHistoryRow = {
  id: string;
  item_id: string;
  status: string;
  severity: string;
  owner: string;
  evidence: string;
  notes: string;
  updated_by: string;
  created_at: string;
};

export type ReleaseCheckItemPatch = {
  status: string;
  severity?: string;
  owner?: string;
  evidence?: string;
  notes?: string;
  updatedBy: string;
};

const RELEASE_CHECK_UNAVAILABLE =
  "Node 后端未配置(缺 Node API Base / 后台内部令牌),发布检查单项无法保存到真实后端。";

export async function getReleaseCheckItems(): Promise<{ live: boolean; rows: ReleaseCheckItem[] }> {
  const real = await node<{ items: ReleaseCheckItem[] }>("/admin/release-check/items");
  if (!real) return { live: false, rows: [] };
  return { live: true, rows: real.items ?? [] };
}

export async function updateReleaseCheckItem(
  id: string,
  patch: ReleaseCheckItemPatch
): Promise<{ ok: boolean; status: number; message?: string; item?: ReleaseCheckItem }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: RELEASE_CHECK_UNAVAILABLE };
  }
  try {
    const res = await fetch(`${BASE}/admin/release-check/items/${encodeURIComponent(id)}`, {
      method: "PATCH",
      headers: { "x-admin-token": TOKEN, "Content-Type": "application/json" },
      body: JSON.stringify(patch),
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { item?: ReleaseCheckItem } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `保存失败(${res.status})` };
    }
    return { ok: true, status: res.status, item: json?.data?.item };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}

export async function listReleaseCheckItemHistory(
  id: string
): Promise<{ ok: boolean; status: number; message?: string; history?: ReleaseCheckHistoryRow[] }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: RELEASE_CHECK_UNAVAILABLE };
  }
  try {
    const res = await fetch(`${BASE}/admin/release-check/items/${encodeURIComponent(id)}/history`, {
      headers: { "x-admin-token": TOKEN },
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { history?: ReleaseCheckHistoryRow[] } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `读取失败(${res.status})` };
    }
    return { ok: true, status: res.status, history: json?.data?.history ?? [] };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}

export async function getReleaseEvidence(
  id: string
): Promise<{ ok: boolean; status: number; message?: string; archive?: ReleaseEvidenceArchiveRow }> {
  if (!BASE || !TOKEN) {
    return { ok: false, status: 503, message: ARCHIVE_UNAVAILABLE_MESSAGE };
  }
  try {
    const res = await fetch(`${BASE}/admin/media/release-evidence/${encodeURIComponent(id)}`, {
      headers: { "x-admin-token": TOKEN },
      cache: "no-store",
    });
    const json = (await res.json().catch(() => ({}))) as { error?: { message?: string }; message?: string; data?: { archive?: ReleaseEvidenceArchiveRow } };
    if (!res.ok) {
      return { ok: false, status: res.status, message: json?.error?.message ?? json?.message ?? `读取失败(${res.status})` };
    }
    return { ok: true, status: res.status, archive: json?.data?.archive };
  } catch {
    return { ok: false, status: 502, message: "无法连接媒体后端,请稍后重试。" };
  }
}
