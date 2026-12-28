import { Router, type Request, type Response } from "express";
import { z } from "zod";
import { AuthService } from "../auth/auth.service.js";
import { env } from "../config/env.js";
import { KwilsDatabase } from "../db/database.js";
import { requireAuth, type AuthenticatedRequest } from "../middleware/auth.middleware.js";

const allowedFlags = new Set([
  "auto_director", "shuttle_tracking", "remote_camera", "hls_community_playback", "venue_capture",
  "cloud_processing", "device_fleet_health", "production_observability", "feed_ranking_v1", "feed_ranking_v2"
]);
const allowedTelemetry = new Set([
  "capture_started", "capture_completed", "capture_failed", "device_connected", "device_disconnected",
  "analysis_started", "analysis_completed", "analysis_failed", "upload_started", "upload_completed",
  "upload_failed", "post_published", "arena_capture_started"
]);
const telemetrySchema = z.object({
  eventId: z.string().uuid(),
  schemaVersion: z.number().int().min(1).max(10),
  name: z.string().refine((value) => allowedTelemetry.has(value)),
  occurredAt: z.string().datetime(),
  environment: z.enum(["development", "staging", "production"]),
  sessionId: z.string().uuid().optional(),
  resourceId: z.string().max(160).optional(),
  errorCode: z.string().regex(/^[a-z0-9._-]{1,80}$/).optional(),
  durationMilliseconds: z.number().int().nonnegative().max(86_400_000).optional()
});

function success<T>(res: Response, data: T): void {
  res.json({ success: true, data, requestId: res.locals.requestId });
}

export function createPlatformRouter(database: KwilsDatabase, authService: AuthService): Router {
  const router = Router();
  const authenticated = requireAuth(authService);

  router.get("/config/feature-flags", (_req, res) => {
    const enabled = database.listFeatureFlags(env.featureFlagNamespace).filter((flag) => allowedFlags.has(flag));
    success(res, {
      environment: env.runtimeEnvironment,
      namespace: env.featureFlagNamespace,
      enabled,
      refreshAfterSeconds: 300,
      fetchedAt: new Date().toISOString()
    });
  });

  router.get("/activity/jobs", authenticated, (req, res) => {
    success(res, database.listActivityJobs((req as AuthenticatedRequest).auth.id));
  });

  router.post("/telemetry/events", authenticated, (req, res) => {
    const event = telemetrySchema.parse(req.body ?? {});
    const accepted = database.recordTelemetryEvent((req as AuthenticatedRequest).auth.id, event);
    success(res, { accepted, duplicate: !accepted });
  });

  return router;
}
