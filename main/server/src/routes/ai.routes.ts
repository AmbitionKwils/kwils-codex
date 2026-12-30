import fs from "node:fs";
import { Router, type NextFunction, type Request, type Response } from "express";
import { z, type ZodSchema } from "zod";
import {
  AIService,
  communityCaptionRequestSchema,
  reviewSummaryRequestSchema,
  trainingTextAssistantRequestSchema,
  videoTitleRequestSchema
} from "../ai/ai.service.js";
import { CloudCoachService } from "../ai/cloud-coach.service.js";
import { LocalVideoAIService, videoAIStageRequestSchema } from "../ai/video-ai.service.js";
import { AuthService } from "../auth/auth.service.js";
import { KwilsDatabase } from "../db/database.js";
import { AppError } from "../errors/app-error.js";
import { AliyunOSS } from "../storage/aliyun-oss.storage.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";
import { createAIRateLimiter } from "../middleware/rate-limit.middleware.js";
import { AIExecutionRegistry } from "../ai/ai-execution-registry.js";
import { MediaEventBus } from "../media/media-events.js";

type AsyncRoute = (req: Request, res: Response, next: NextFunction) => Promise<void>;

export function createAIRouter(
  aiService: AIService,
  authService: AuthService,
  database?: KwilsDatabase,
  videoAIService?: LocalVideoAIService,
  oss?: AliyunOSS,
  eventBus: MediaEventBus = new MediaEventBus(),
  cloudCoachService?: CloudCoachService
): Router {
  const router = Router();
  const executions = new AIExecutionRegistry();
  router.use(createAIRateLimiter());
  router.use(requireAuth(authService));

  router.post("/cloud-coach/post-match-report", asyncRoute(async (req, res) => {
    const input = parseRequest(cloudCoachTextSchema, req.body);
    if (!cloudCoachService) throw new AppError(501, "CLOUD_COACH_NOT_READY", "云端教练暂不可用。");
    sendSuccess(res, await cloudCoachService.postMatchReport(input));
  }));

  router.post("/cloud-coach/highlight-caption", asyncRoute(async (req, res) => {
    const input = parseRequest(cloudCoachTextSchema, req.body);
    if (!cloudCoachService) throw new AppError(501, "CLOUD_COACH_NOT_READY", "云端教练暂不可用。");
    sendSuccess(res, await cloudCoachService.highlightCaption(input));
  }));

  router.post("/review-summary", asyncRoute(async (req, res) => {
    const input = parseRequest(reviewSummaryRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runTrackedAIJob(
      database,
      userId,
      "review_summary",
      input,
      async () => aiService.generateReviewSummary(input),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/video-title", asyncRoute(async (req, res) => {
    const input = parseRequest(videoTitleRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runTrackedAIJob(
      database,
      userId,
      "video_title",
      input,
      async () => aiService.generateVideoTitle(input),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/community-caption", asyncRoute(async (req, res) => {
    const input = parseRequest(communityCaptionRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runTrackedAIJob(
      database,
      userId,
      "community_caption",
      input,
      async () => aiService.generateCommunityCaption(input),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/training-text-assistant", asyncRoute(async (req, res) => {
    const input = parseRequest(trainingTextAssistantRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runTrackedAIJob(
      database,
      userId,
      "training_text_assistant",
      input,
      async () => aiService.generateTrainingTextAssistant(input),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/court-detect", asyncRoute(async (req, res) => {
    const input = parseRequest(videoAIStageRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runVideoAIJob(
      database,
      videoAIService,
      userId,
      "court_detect",
      input,
      (jobId, signal) => videoAIService!.detectCourt(input, jobId, userId, signal),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/framing-suggestion", asyncRoute(async (req, res) => {
    const input = parseRequest(videoAIStageRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runVideoAIJob(
      database,
      videoAIService,
      userId,
      "framing_suggestion",
      input,
      (jobId, signal) => videoAIService!.suggestFraming(input, jobId, userId, signal),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/video-analyze", asyncRoute(async (req, res) => {
    const input = parseRequest(videoAIStageRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runVideoAIJob(
      database,
      videoAIService,
      userId,
      "video_analyze",
      input,
      (jobId, signal) => videoAIService!.analyzeVideo(input, jobId, userId, signal),
      executions
    );
    sendSuccess(res, result);
  }));

  router.post("/auto-edit", asyncRoute(async (req, res) => {
    const input = parseRequest(videoAIStageRequestSchema, req.body);
    const userId = (req as AuthenticatedRequest).auth.id;
    const result = await runVideoAIJob(
      database,
      videoAIService,
      userId,
      "auto_edit",
      input,
      (jobId, signal) => videoAIService!.autoEdit(input, jobId, userId, signal),
      executions
    );
    sendSuccess(res, result);
  }));

  router.get("/highlight-clips/:id/file", asyncRoute(async (req, res) => {
    if (!videoAIService) {
      throw new AppError(501, "AI_VIDEO_PIPELINE_NOT_READY", "视频 AI 服务未初始化，请检查后端启动配置。");
    }
    const clip = videoAIService.highlightClipFile(routeID(req), (req as AuthenticatedRequest).auth.id);
    if (oss?.configured) {
      res.redirect(oss.url(oss.key("ai-exports", clip.filename)));
      return;
    }
    if (!fs.existsSync(clip.filePath)) {
      throw new AppError(404, "HIGHLIGHT_CLIP_FILE_NOT_FOUND", "AI 高光文件不存在，请重新生成。");
    }
    res.setHeader("Content-Type", clip.mimeType);
    res.setHeader("Content-Disposition", `attachment; filename="${clip.filename}"`);
    res.download(clip.filePath, clip.filename);
  }));

  router.get("/highlight-clips/:id/cover", asyncRoute(async (req, res) => {
    if (!videoAIService) {
      throw new AppError(501, "AI_VIDEO_PIPELINE_NOT_READY", "视频 AI 服务未初始化，请检查后端启动配置。");
    }
    const cover = videoAIService.highlightClipCover(routeID(req), (req as AuthenticatedRequest).auth.id);
    if (oss?.configured) {
      res.redirect(oss.url(oss.key("ai-exports", cover.filename)));
      return;
    }
    if (!fs.existsSync(cover.filePath)) {
      throw new AppError(404, "HIGHLIGHT_CLIP_COVER_FILE_NOT_FOUND", "AI 高光封面文件不存在，请重新生成。");
    }
    res.type(cover.mimeType).sendFile(cover.filePath);
  }));

  router.get("/jobs/:id", asyncRoute(async (req, res) => {
    if (!database) {
      throw new AppError(501, "AI_JOBS_NOT_READY", "AI 任务查询接口已预留，任务流水线将在视频 AI 阶段启用。");
    }
    const job = database.aiJob(routeID(req));
    // Collapse not-found and not-owner into the same 404 so job ids cannot be probed.
    if (!job || job.userId !== (req as AuthenticatedRequest).auth.id) {
      throw new AppError(404, "AI_JOB_NOT_FOUND", "这个 AI 任务不存在或已被清理。");
    }
    sendSuccess(res, job);
  }));

  router.post("/jobs/:id/cancel", asyncRoute(async (req, res) => {
    if (!database) throw new AppError(501, "AI_JOBS_NOT_READY", "AI 任务服务未初始化。");
    const userId = (req as AuthenticatedRequest).auth.id;
    const id = routeID(req);
    const job = database.aiJob(id);
    if (!job || job.userId !== userId) {
      throw new AppError(404, "AI_JOB_NOT_FOUND", "这个 AI 任务不存在或已被清理。");
    }
    if (job.status === "cancelled") {
      sendSuccess(res, { job, cancelled: true, alreadyCancelled: true });
      return;
    }
    if (!ACTIVE_AI_JOB_STATES.has(job.status)) {
      throw new AppError(409, "AI_JOB_ALREADY_FINISHED", `任务已进入 ${job.status} 状态，不能再终止。`);
    }

    const processInterrupted = executions.cancel(id, userId);
    const cancelled = database.cancelAIJob(id)!;
    const mediaJob = database.getMediaAIJob(id);
    if (mediaJob?.user_id === userId && ACTIVE_MEDIA_JOB_STATES.has(mediaJob.state)) {
      database.cancelMediaAIJob(id);
    }
    database.insertMediaAudit({
      userId, actor: "user", action: "aijob.cancel", subjectType: "AIJob", subjectId: id,
      detail: `from=${job.status}; process_interrupted=${processInterrupted}`
    });
    eventBus.publish("media_ai_job.updated", { id, userId, action: "cancel", state: "cancelled" });
    sendSuccess(res, { job: cancelled, cancelled: true, alreadyCancelled: false, processInterrupted });
  }));

  return router;
}

function asyncRoute(handler: AsyncRoute) {
  return (req: Request, res: Response, next: NextFunction): void => {
    void handler(req, res, next).catch((error: unknown) => {
      if (error instanceof AIJobFailedError) {
        const original = error.original;
        const statusCode = original instanceof AppError ? original.statusCode : 500;
        const code = original instanceof AppError ? original.code : "AI_JOB_FAILED";
        const message = original instanceof AppError
          ? original.message
          : "AI 任务处理失败，请稍后重试。";
        res.status(statusCode).json({
          success: false,
          error: { code, message },
          data: { job: error.job },
          requestId: res.locals.requestId
        });
        return;
      }
      if (error instanceof AIJobCancelledError) {
        res.status(409).json({
          success: false,
          error: { code: "AI_JOB_CANCELLED", message: "AI 任务已终止。" },
          data: { job: error.job },
          requestId: res.locals.requestId
        });
        return;
      }
      next(error);
    });
  };
}

// Raised once an AI job row exists and then the pipeline fails. It carries the
// persisted (already-failed) job so the error response can expose jobId + status +
// statusHistory, letting the client follow up via GET /api/ai/jobs/:id.
class AIJobFailedError extends Error {
  constructor(
    readonly original: unknown,
    readonly job: ReturnType<KwilsDatabase["failAIJob"]>
  ) {
    super("AI job failed");
    this.name = "AIJobFailedError";
  }
}

class AIJobCancelledError extends Error {
  constructor(readonly job: NonNullable<ReturnType<KwilsDatabase["aiJob"]>>) {
    super("AI job cancelled");
    this.name = "AIJobCancelledError";
  }
}

function parseRequest<T>(schema: ZodSchema<T>, body: unknown): T {
  const parsed = schema.safeParse(body);
  if (!parsed.success) {
    throw new AppError(
      400,
      "INVALID_REQUEST",
      parsed.error.issues[0]?.message || "请求内容不完整。"
    );
  }
  return parsed.data;
}

function sendSuccess<T>(res: Response, data: T): void {
  res.json({
    success: true,
    data,
    requestId: res.locals.requestId
  });
}

async function runTrackedAIJob<T extends object>(
  database: KwilsDatabase | undefined,
  userId: string,
  kind: string,
  input: unknown,
  run: (jobId: string | undefined, signal: AbortSignal) => Promise<T>,
  executions: AIExecutionRegistry,
  options: { preferredJobId?: string; videoId?: string } = {}
): Promise<T & { jobId?: string; jobStatus?: string }> {
  const job = database?.createAIJob({
    id: options.preferredJobId,
    kind,
    userId,
    videoId: options.videoId,
    input
  });
  const signal = job ? executions.begin(job.id, userId) : new AbortController().signal;
  try {
    if (database && job) {
      database.markAIJobProcessing(job.id);
    }
    const result = await run(job?.id, signal);
    if (!database || !job) {
      return result;
    }
    const completed = database.completeAIJob(job.id, result);
    if (completed.status === "cancelled") throw new AIJobCancelledError(completed);
    return {
      ...result,
      jobId: completed.id,
      jobStatus: completed.status
    };
  } catch (error) {
    if (database && job) {
      const current = database.aiJob(job.id);
      if (current?.status === "cancelled" || isAbortError(error)) {
        const cancelled = current?.status === "cancelled" ? current : database.cancelAIJob(job.id);
        if (cancelled) throw new AIJobCancelledError(cancelled);
      }
      const failedJob = database.failAIJob(
        job.id,
        error instanceof Error ? error.message : "AI job failed"
      );
      throw new AIJobFailedError(error, failedJob);
    }
    throw error;
  } finally {
    if (job) executions.finish(job.id);
  }
}

async function runVideoAIJob<T extends object>(
  database: KwilsDatabase | undefined,
  videoAIService: LocalVideoAIService | undefined,
  userId: string,
  kind: string,
  input: import("../ai/video-ai.service.js").VideoAIStageRequest,
  run: (jobId: string, signal: AbortSignal) => Promise<T>,
  executions: AIExecutionRegistry
): Promise<T & { jobId?: string; jobStatus?: string }> {
  if (!database || !videoAIService) {
    throw new AppError(501, "AI_VIDEO_PIPELINE_NOT_READY", "视频 AI 服务未初始化，请检查后端启动配置。");
  }
  return runTrackedAIJob(database, userId, kind, input, async (jobId, signal) => {
    if (!jobId) {
      throw new AppError(500, "AI_JOB_NOT_CREATED", "AI 任务创建失败。");
    }
    return run(jobId, signal);
  }, executions, {
    preferredJobId: input.jobId,
    videoId: database.videoFile(input.videoId) ? input.videoId : undefined
  });
}

function isAbortError(error: unknown): boolean {
  return error instanceof Error && (error.name === "AbortError" || error.name === "ABORT_ERR");
}

const ACTIVE_AI_JOB_STATES = new Set(["queued", "processing", "running"]);
const ACTIVE_MEDIA_JOB_STATES = new Set(["queued", "uploading_inputs", "processing", "waiting_model", "waiting_retry"]);

const cloudCoachTextSchema = z.object({
  text: z.string().trim().min(1, "描述不能为空。").max(2_000, "描述不能超过 2000 字。")
});

function routeID(req: Request): string {
  const id = req.params.id;
  if (typeof id !== "string" || id.trim().length === 0) {
    throw new AppError(400, "INVALID_REQUEST", "请求参数无效。");
  }
  return id;
}
