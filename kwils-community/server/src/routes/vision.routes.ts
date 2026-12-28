import { Router, type NextFunction, type Request, type Response } from "express";
import { AuthService } from "../auth/auth.service.js";
import { requireAuth } from "../middleware/auth.middleware.js";

type AsyncRoute = (req: Request, res: Response, next: NextFunction) => Promise<void>;
function asyncRoute(fn: AsyncRoute) {
  return (req: Request, res: Response, next: NextFunction) => { fn(req, res, next).catch(next); };
}

const uid = () => `job_${Math.random().toString(36).slice(2, 10)}`;

// In-memory job store for mock async jobs (highlight / rally / replay).
type Job = { id: string; kind: string; createdAt: number; result: unknown };
const jobs = new Map<string, Job>();

/**
 * Mock vision + replay inference routes. Returns协议-shaped data so the iOS
 * VisionService can switch backend = .cloud今天就联调。后续接 GPU 推理时,只换实现,
 * 协议与返回结构不变。See ai/docs/INFERENCE_API.md.
 */
export function createVisionRouter(authService: AuthService): Router {
  const router = Router();
  router.use(requireAuth(authService));

  router.post("/court-detect", asyncRoute(async (_req, res) => {
    res.json({
      corners: [[0.16, 0.2], [0.84, 0.2], [0.88, 0.82], [0.12, 0.82]],
      lines: [],
      confidence: 0.96,
      status: "success",
      mock: true
    });
  }));

  router.post("/player-detect", asyncRoute(async (_req, res) => {
    res.json({
      players: [
        { id: "A1", bbox: [0.42, 0.55, 0.12, 0.28], side: "near", team: "A" },
        { id: "B1", bbox: [0.46, 0.18, 0.1, 0.22], side: "far", team: "B" }
      ],
      mode: "singles",
      mock: true
    });
  }));

  router.post("/shuttlecock-detect", asyncRoute(async (_req, res) => {
    const points = Array.from({ length: 8 }, (_v, i) => ({
      t: i * 0.1, x: 0.3 + i * 0.05, y: 0.5 - i * 0.03, visible: true
    }));
    res.json({ points, speedIndex: 62, mock: true });
  }));

  router.post("/highlight-detect", asyncRoute(async (_req, res) => {
    const id = uid();
    jobs.set(id, { id, kind: "highlight", createdAt: Date.now(), result: {
      highlights: [
        { start: 122, end: 142, type: "杀球", confidence: 0.91 },
        { start: 305, end: 325, type: "多拍", confidence: 0.86 }
      ]
    }});
    res.status(202).json({ jobId: id, status: "processing" });
  }));

  router.post("/rally-segment", asyncRoute(async (_req, res) => {
    const id = uid();
    jobs.set(id, { id, kind: "rally", createdAt: Date.now(), result: {
      rallies: [
        { id: 1, start: 60, end: 88, strokes: 14, winner: "A" },
        { id: 2, start: 96, end: 121, strokes: 9, winner: "B" }
      ]
    }});
    res.status(202).json({ jobId: id, status: "processing" });
  }));

  router.get("/job/:id", asyncRoute(async (req, res) => {
    const job = jobs.get(String(req.params.id));
    if (!job) { res.status(404).json({ error: { code: "not_found", message: "job not found" } }); return; }
    res.json({ jobId: job.id, status: "done", result: job.result });
  }));

  return router;
}

/** Mock replay generation: POST /generate -> jobId; GET /status/:id -> stepped progress. */
export function createReplayRouter(authService: AuthService): Router {
  const router = Router();
  router.use(requireAuth(authService));

  router.post("/generate", asyncRoute(async (_req, res) => {
    const id = uid();
    jobs.set(id, { id, kind: "replay", createdAt: Date.now(), result: null });
    res.status(202).json({ jobId: id, status: "processing" });
  }));

  router.get("/status/:id", asyncRoute(async (req, res) => {
    const job = jobs.get(String(req.params.id));
    if (!job) { res.status(404).json({ error: { code: "not_found", message: "job not found" } }); return; }
    const steps = ["sync", "rally", "highlight", "timeline", "cover", "clip"];
    const elapsed = (Date.now() - job.createdAt) / 1000;
    const idx = Math.min(steps.length - 1, Math.floor(elapsed / 2));
    const done = elapsed >= steps.length * 2;
    res.json({
      jobId: job.id,
      step: steps[idx],
      progress: done ? 1 : Math.min(0.99, elapsed / (steps.length * 2)),
      etaSeconds: done ? 0 : Math.max(0, Math.round(steps.length * 2 - elapsed)),
      status: done ? "done" : "running",
      result: done ? { rallies: 28, highlights: 12, clipSeconds: 36 } : null
    });
  }));

  return router;
}
