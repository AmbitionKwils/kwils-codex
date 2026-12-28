import { Router, type Request, type Response } from "express";
import { timingSafeEqual } from "node:crypto";
import { z } from "zod";
import { AuthService } from "../auth/auth.service.js";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";
import { MediaEventBus, formatSSE, makeEvent, type MediaEventFilter } from "../media/media-events.js";

function sendSuccess<T>(res: Response, data: T, statusCode = 200): void {
  res.status(statusCode).json({ success: true, data, requestId: res.locals.requestId });
}

const asyncRoute = (fn: (req: Request, res: Response) => Promise<void>) =>
  (req: Request, res: Response, next: (err?: unknown) => void) => { fn(req, res).catch(next); };

// 后台内部调用鉴权(与 admin.routes 同机制:x-admin-token = KWILS_ADMIN_INTERNAL_TOKEN)。
function assertAdminAccess(req: Request): void {
  const configured = process.env.KWILS_ADMIN_INTERNAL_TOKEN?.trim() || "";
  if (!configured) {
    if ((process.env.NODE_ENV?.trim() || "development") === "production") {
      throw new AppError(503, "ADMIN_INTERNAL_TOKEN_REQUIRED", "后台内部调用密钥未配置,已拒绝公开管理接口。");
    }
    return;
  }
  const provided = req.get("x-admin-token")?.trim() || "";
  const a = Buffer.from(provided), b = Buffer.from(configured);
  if (a.length !== b.length || !timingSafeEqual(a, b)) {
    throw new AppError(401, "ADMIN_UNAUTHORIZED", "后台内部调用鉴权失败。");
  }
}

function openMediaEventStream(
  req: Request,
  res: Response,
  eventBus: MediaEventBus,
  filter?: MediaEventFilter
): void {
  res.status(200).set({
    "Content-Type": "text/event-stream; charset=utf-8",
    "Cache-Control": "no-cache, no-transform",
    Connection: "keep-alive",
    "X-Accel-Buffering": "no",
  });
  res.write("retry: 3000\n\n");
  res.write(formatSSE(makeEvent("heartbeat", { hello: true })));
  const unsubscribe = eventBus.subscribe(res, filter);
  const heartbeat = setInterval(() => {
    try { res.write(formatSSE(makeEvent("heartbeat"))); } catch { /* 客户端已断 */ }
  }, 15_000);
  if (typeof heartbeat.unref === "function") heartbeat.unref();
  req.on("close", () => { clearInterval(heartbeat); unsubscribe(); });
}

function eventBelongsToUser(event: { type: string; data: unknown }, userId: string): boolean {
  if (event.type === "heartbeat") return true;
  if (!event.data || typeof event.data !== "object" || !("userId" in event.data)) return false;
  return String(event.data.userId) === userId;
}

// 服务端再脱敏:即便客户端已脱敏,入库前再过一遍,作为纵深防御,绝不存档 token/API key。
// 与 apps/admin/lib/media/media-release-evidence.mjs 的 redactSecrets 保持同一组规则。
export function redactReleaseSecrets(value: unknown): string {
  if (value == null) return "";
  return String(value)
    .replace(/(KWILS_ADMIN_INTERNAL_TOKEN\s*=\s*)[^\s,;]+/gi, "$1<redacted>")
    .replace(/(x-admin-token\s*[:=]\s*)[^\s,;]+/gi, "$1<redacted>")
    .replace(/(authorization\s*[:=]\s*bearer\s+)[^\s,;]+/gi, "$1<redacted>")
    .replace(/\bsk-[A-Za-z0-9_-]{8,}\b/g, "sk-<redacted>")
    .replace(/\b[A-Za-z0-9_-]{32,}\b/g, "<redacted>");
}

const releaseEvidenceSchema = z.object({
  operator: z.string().max(200).optional().default(""),
  environment: z.string().max(120).optional().default(""),
  conclusion: z.enum(["READY", "READY_WITH_WARNINGS", "BLOCKED"]),
  ready: z.boolean().optional().default(false),
  blockers: z.array(z.string().max(2000)).max(200).optional().default([]),
  warnings: z.array(z.string().max(2000)).max(200).optional().default([]),
  evidenceText: z.string().min(1).max(20000),
});

const reviewSchema = z.object({
  reviewer: z.string().trim().min(1, "reviewer 必填").max(200),
  decision: z.enum(["pending", "accepted", "rejected", "needs_changes"]),
  note: z.string().max(2000).optional().default(""),
}).refine(
  (v) => !["rejected", "needs_changes"].includes(v.decision) || v.note.trim().length > 0,
  { message: "退回 / 需修改 时必须填写审批意见(note)。", path: ["note"] },
);

const syncSchema = z.object({
  assets: z.array(z.object({
    id: z.string().min(1), title: z.string().max(200), courtName: z.string().max(200).optional(),
    durationSeconds: z.number().nonnegative().optional(),
    resolution: z.string().max(40).nullable().optional(), frameRate: z.number().int().positive().max(240).nullable().optional(),
    sessionState: z.string().max(40).nullable().optional(),
    cameraSlotIds: z.array(z.string().max(80)).max(12).nullable().optional(),
    activeSlotId: z.string().max(80).nullable().optional(),
    captureMode: z.enum(["record", "highlight", "training", "match", "live"]).nullable().optional(),
    failureReason: z.string().max(800).nullable().optional(),
    byteSize: z.number().nonnegative().optional(),
    uploadState: z.string().max(40).optional(), aiState: z.string().max(40).nullable().optional(),
    highlightCount: z.number().int().nonnegative().optional(), remoteVideoId: z.string().nullable().optional(),
    createdAt: z.string().optional(),
  })).max(500).optional(),
  aiJobs: z.array(z.object({
    id: z.string().min(1), type: z.string().max(60), assetId: z.string().nullable().optional(),
    providerId: z.string().nullable().optional(), modelName: z.string().nullable().optional(),
    executedLocally: z.boolean().optional(), state: z.string().max(40), progress: z.number().optional(),
    costEstimate: z.number().optional(), retryCount: z.number().int().optional(),
    error: z.string().max(800).nullable().optional(), createdAt: z.string().optional(), updatedAt: z.string().optional(),
  })).max(500).optional(),
  exports: z.array(z.object({
    id: z.string().min(1), timelineName: z.string().max(200).optional(), preset: z.string().max(60).optional(),
    aspectRatio: z.string().max(20).optional(), state: z.string().max(40), progress: z.number().optional(),
    outputSizeBytes: z.number().nullable().optional(), createdAt: z.string().optional(),
  })).max(500).optional(),
  audit: z.array(z.object({
    id: z.string().min(1), at: z.string().optional(), actor: z.string().max(60), action: z.string().max(80),
    subjectType: z.string().max(60), subjectId: z.string().max(80), detail: z.string().max(400).optional(),
  })).max(1000).optional(),
});

/**
 * 媒体系统真实数据源:
 *   App ──POST /media/sync──▶ 持久化(每用户)
 *   后台 ──GET /admin/media/*(x-admin-token)──▶ 跨用户聚合读取
 * 这让后台媒体控制台从 mock 切换到真实数据(替换 apps/admin 的 mock 层即可)。
 */
export function createMediaSyncRouter(
  database: KwilsDatabase,
  authService: AuthService,
  eventBus: MediaEventBus = new MediaEventBus()
): Router {
  const router = Router();
  const authenticated = requireAuth(authService);

  router.post("/media/sync", authenticated, asyncRoute(async (req, res) => {
    const auth = (req as AuthenticatedRequest).auth;
    const parsed = syncSchema.safeParse(req.body ?? {});
    if (!parsed.success) {
      throw new AppError(400, "INVALID_REQUEST", parsed.error.issues[0]?.message || "媒体同步内容不完整。");
    }
    const counts = database.syncMedia(auth.id, parsed.data);
    // 写库后发近实时事件(admin 媒体页据此更新,无需手动刷新)。
    if (counts.assets > 0) eventBus.publish("media_asset.updated", { userId: auth.id, count: counts.assets });
    if (counts.aiJobs > 0) eventBus.publish("media_ai_job.updated", { userId: auth.id, count: counts.aiJobs, source: "sync" });
    sendSuccess(res, { synced: counts });
  }));

  // ── 后台 SSE 事件流(x-admin-token)──────────────────────────────────────
  // 浏览器 EventSource 不能带自定义头,故由 Next 代理 /api/admin/media/events 注入 token。
  router.get("/admin/media/events", (req, res, next) => {
    try { assertAdminAccess(req); } catch (error) { next(error); return; }
    openMediaEventStream(req, res, eventBus);
  });

  // App 当前用户事件流(Bearer token):只下发属于该用户的媒体事件,避免跨账号泄漏。
  router.get("/media/events", authenticated, (req, res) => {
    const auth = (req as AuthenticatedRequest).auth;
    openMediaEventStream(req, res, eventBus, (event) => eventBelongsToUser(event, auth.id));
  });

  router.get("/media/overview", authenticated, asyncRoute(async (req, res) => {
    const auth = (req as AuthenticatedRequest).auth;
    sendSuccess(res, database.mediaOverview(auth.id));
  }));

  // App 拉回自己的 AI 任务状态(反映后台 retry/cancel 的最新 state)。仅当前用户数据。
  router.get("/media/jobs", authenticated, asyncRoute(async (req, res) => {
    const auth = (req as AuthenticatedRequest).auth;
    sendSuccess(res, { jobs: database.listUserMediaAIJobs(auth.id, 200) });
  }));

  // ── 后台聚合(x-admin-token)──────────────────────────────────────────
  router.get("/admin/media/dashboard", asyncRoute(async (req, res) => {
    assertAdminAccess(req); sendSuccess(res, database.mediaAdminDashboard());
  }));
  router.get("/admin/media/assets", asyncRoute(async (req, res) => {
    assertAdminAccess(req); sendSuccess(res, { assets: database.listMediaAssets(200) });
  }));
  router.get("/admin/media/ai-jobs", asyncRoute(async (req, res) => {
    assertAdminAccess(req); sendSuccess(res, { jobs: database.listMediaAIJobs(200) });
  }));
  router.get("/admin/media/exports", asyncRoute(async (req, res) => {
    assertAdminAccess(req); sendSuccess(res, { exports: database.listMediaExports(200) });
  }));
  router.get("/admin/media/audit", asyncRoute(async (req, res) => {
    assertAdminAccess(req); sendSuccess(res, { audit: database.listMediaAudit(300) });
  }));

  // ── 发布证据归档(x-admin-token):把脱敏证据落到真实后端,不再只存浏览器 ──
  router.get("/admin/media/release-evidence", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    sendSuccess(res, { archives: database.listReleaseEvidence(100) });
  }));

  router.get("/admin/media/release-evidence/:id", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const id = String(req.params.id);
    const archive = database.getReleaseEvidence(id);
    if (!archive) throw new AppError(404, "RELEASE_EVIDENCE_NOT_FOUND", "发布证据归档不存在。");
    sendSuccess(res, { archive });
  }));

  // 审批/签字:发布经理对归档证据正式接受/退回(x-admin-token)。
  router.patch("/admin/media/release-evidence/:id/review", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const id = String(req.params.id);
    const parsed = reviewSchema.safeParse(req.body ?? {});
    if (!parsed.success) {
      throw new AppError(400, "INVALID_REQUEST", parsed.error.issues[0]?.message || "审批输入不完整。");
    }
    const { reviewer, decision, note } = parsed.data;
    const updated = database.reviewReleaseEvidence(id, {
      reviewer: redactReleaseSecrets(reviewer),
      decision,
      note: redactReleaseSecrets(note),
    });
    if (!updated) throw new AppError(404, "RELEASE_EVIDENCE_NOT_FOUND", "发布证据归档不存在。");
    sendSuccess(res, { archive: updated });
  }));

  // 审批历史(审计):返回某条发布证据的全部审批决定,最新在前(x-admin-token)。
  router.get("/admin/media/release-evidence/:id/reviews", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const id = String(req.params.id);
    if (!database.getReleaseEvidence(id)) {
      throw new AppError(404, "RELEASE_EVIDENCE_NOT_FOUND", "发布证据归档不存在。");
    }
    sendSuccess(res, { reviews: database.listReleaseEvidenceReviews(id) });
  }));

  // 发布门禁前置条件:是否存在被接受(accepted)的发布证据归档(x-admin-token)。
  router.get("/admin/media/release-evidence-gate", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const acceptedCount = database.countAcceptedReleaseEvidence();
    sendSuccess(res, { acceptedCount, hasAccepted: acceptedCount > 0 });
  }));

  router.post("/admin/media/release-evidence", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const parsed = releaseEvidenceSchema.safeParse(req.body ?? {});
    if (!parsed.success) {
      throw new AppError(400, "INVALID_REQUEST", parsed.error.issues[0]?.message || "发布证据内容不完整。");
    }
    const input = parsed.data;
    // 入库前再脱敏一遍(纵深防御),含证据正文与阻塞/提醒项。
    const safeText = redactReleaseSecrets(input.evidenceText);
    const blockers = input.blockers.map(redactReleaseSecrets);
    const warnings = input.warnings.map(redactReleaseSecrets);
    const row = database.insertReleaseEvidence({
      operator: redactReleaseSecrets(input.operator),
      environment: redactReleaseSecrets(input.environment),
      conclusion: input.conclusion,
      ready: input.ready,
      blockerCount: blockers.length,
      warningCount: warnings.length,
      evidenceText: safeText,
      summary: { blockers, warnings },
    });
    sendSuccess(res, { archive: row }, 201);
  }));

  // ── 后台 AI 任务运维:重试 / 取消(x-admin-token)──────────────────────
  // 保守状态机:retry 仅限失败/已取消;cancel 仅限未完成的活跃态。写 media_audit。
  router.patch("/admin/media/ai-jobs/:id", asyncRoute(async (req, res) => {
    assertAdminAccess(req);
    const id = String(req.params.id);
    const job = database.getMediaAIJob(id);
    if (!job) throw new AppError(404, "JOB_NOT_FOUND", "AI 任务不存在。");

    const action = String((req.body ?? {}).action ?? "");
    if (action !== "retry" && action !== "cancel") {
      throw new AppError(400, "BAD_JOB_ACTION", "action 必须是 retry 或 cancel。");
    }

    if (action === "retry") {
      if (!RETRYABLE_JOB_STATES.has(job.state)) {
        throw new AppError(409, "JOB_ACTION_NOT_ALLOWED", `当前状态(${job.state})不可重试,仅失败或已取消的任务可重试。`);
      }
      database.retryMediaAIJob(id);
      database.insertMediaAudit({ userId: job.user_id, actor: "admin", action: "aijob.retry", subjectType: "AIJob", subjectId: id, detail: `from=${job.state}` });
    } else {
      if (!ACTIVE_JOB_STATES.has(job.state)) {
        throw new AppError(409, "JOB_ACTION_NOT_ALLOWED", `当前状态(${job.state})不可取消,仅进行中的任务可取消。`);
      }
      database.cancelMediaAIJob(id);
      database.insertMediaAudit({ userId: job.user_id, actor: "admin", action: "aijob.cancel", subjectType: "AIJob", subjectId: id, detail: `from=${job.state}` });
    }

    const updated = database.getMediaAIJob(id);
    // 近实时:广播任务已更新,admin 媒体页据此刷新对应行。
    eventBus.publish("media_ai_job.updated", { id, action, state: updated?.state, userId: job.user_id });
    sendSuccess(res, { job: updated, action });
  }));

  return router;
}

const ACTIVE_JOB_STATES = new Set(["queued", "uploading_inputs", "processing", "waiting_model", "waiting_retry"]);
const RETRYABLE_JOB_STATES = new Set(["failed", "cancelled"]);
