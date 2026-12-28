import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, describe, it } from "node:test";
import request from "supertest";
import { AuthService } from "../src/auth/auth.service.js";
import { createApp } from "../src/app.js";
import { KwilsDatabase } from "../src/db/database.js";
import { LocalVideoStorage } from "../src/storage/local-video.storage.js";

const temporaryDirectories: string[] = [];
afterEach(() => {
  for (const directory of temporaryDirectories.splice(0)) {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

function ctx() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-media-test-"));
  temporaryDirectories.push(directory);
  const database = new KwilsDatabase(":memory:");
  const authService = new AuthService("test-secret", 3600);
  const storage = new LocalVideoStorage(directory);
  const app = createApp({
    database,
    authService,
    videoStorage: storage,
    newsService: { async list() { return []; } }
  });
  return { app, database, authService };
}

describe("媒体同步 media-sync routes", () => {
  it("App 同步媒体后,用户 overview 反映真实计数;未登录 401;幂等", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    const token = c.authService.issueToken(user);

    await request(c.app).post("/media/sync").expect(401);

    const payload = {
      assets: [{ id: "a1", title: "训练回放", durationSeconds: 120, byteSize: 1000, uploadState: "completed", aiState: "completed", highlightCount: 2 }],
      aiJobs: [
        { id: "j1", type: "highlight_cloud", state: "completed", executedLocally: false, providerId: "deepseek" },
        { id: "j2", type: "shuttle_track", state: "failed", error: "需先上传" },
      ],
      exports: [{ id: "e1", timelineName: "高光", state: "completed", progress: 1, outputSizeBytes: 5000 }],
      audit: [{ id: "au1", actor: "user", action: "upload.completed", subjectType: "UploadTask", subjectId: "a1" }],
    };
    const sync = await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token}`).send(payload).expect(200);
    assert.equal(sync.body.data.synced.assets, 1);
    assert.equal(sync.body.data.synced.aiJobs, 2);

    const overview = await request(c.app).get("/media/overview").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(overview.body.data.assets, 1);
    assert.equal(overview.body.data.failedJobs, 1);

    // 再同步同 id:幂等,不重复计数。
    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token}`).send(payload).expect(200);
    const overview2 = await request(c.app).get("/media/overview").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(overview2.body.data.assets, 1);
  });

  it("后台聚合跨用户读取(开发模式无 token 放行)", async () => {
    const c = ctx();
    const u1 = c.database.createUser({ id: "ua", email: "ua@example.com", passwordHash: "h", nickname: "A" });
    const u2 = c.database.createUser({ id: "ub", email: "ub@example.com", passwordHash: "h", nickname: "B" });
    c.database.syncMedia(u1.id, {
      assets: [{ id: "a1", title: "A的录像" }],
      exports: [{ id: "e1", timelineName: "A的高光", preset: "1080p · 30fps", state: "completed", progress: 1, outputSizeBytes: 8000 }],
    });
    c.database.syncMedia(u2.id, {
      assets: [{ id: "a2", title: "B的录像" }],
      aiJobs: [{ id: "j1", type: "court_detect", state: "failed", assetId: "a2", providerId: "deepseek" }],
    });

    const dash = await request(c.app).get("/admin/media/dashboard").expect(200);
    assert.equal(dash.body.data.totalAssets, 2);
    assert.equal(dash.body.data.totalUsers, 2);
    assert.equal(dash.body.data.failedJobs, 1);

    // 资产:JOIN users 出真实昵称(而非 user_id)。
    const assets = await request(c.app).get("/admin/media/assets").expect(200);
    const assetRows = assets.body.data.assets as Array<{ owner_nickname: string }>;
    assert.equal(assetRows.length, 2);
    assert.ok(assetRows.some((a) => a.owner_nickname === "A"));
    assert.ok(assetRows.some((a) => a.owner_nickname === "B"));

    // AI 任务:JOIN users + media_assets 出昵称与资产标题。
    const jobs = await request(c.app).get("/admin/media/ai-jobs").expect(200);
    const jobRows = jobs.body.data.jobs as Array<{ owner_nickname: string; asset_title: string | null }>;
    assert.ok(jobRows.some((j) => j.owner_nickname === "B" && j.asset_title === "B的录像"));

    // 导出:JOIN users 出昵称。
    const exports = await request(c.app).get("/admin/media/exports").expect(200);
    const exportRows = exports.body.data.exports as Array<{ owner_nickname: string; timeline_name: string }>;
    assert.ok(exportRows.some((e) => e.owner_nickname === "A" && e.timeline_name === "A的高光"));
  });

  it("后台录像聚合保留 App 同步的真实录制会话元数据", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "u-meta", email: "meta@example.com", passwordHash: "h", nickname: "元数据用户" });
    const token = c.authService.issueToken(user);

    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token}`).send({
      assets: [{
        id: "asset-meta",
        title: "4K 多机位训练",
        courtName: "青岛羽羽中心 · 8号场",
        durationSeconds: 366,
        byteSize: 42_000,
        uploadState: "failed",
        aiState: "waiting_retry",
        highlightCount: 3,
        resolution: "2160p",
        frameRate: 60,
        sessionState: "failed",
        cameraSlotIds: ["wide", "tele"],
        activeSlotId: "tele",
        captureMode: "match",
        failureReason: "网络中断,等待续传",
        remoteVideoId: "cloud-video-42",
        createdAt: "2026-06-20T07:00:00.000Z",
      }],
    }).expect(200);

    const assets = await request(c.app).get("/admin/media/assets").expect(200);
    const row = (assets.body.data.assets as Array<{
      id: string;
      resolution: string | null;
      frame_rate: number | null;
      session_state: string | null;
      camera_slot_ids: string | null;
      active_slot_id: string | null;
      capture_mode: string | null;
      failure_reason: string | null;
    }>).find((r) => r.id === "asset-meta");

    assert.ok(row);
    assert.equal(row.resolution, "2160p");
    assert.equal(row.frame_rate, 60);
    assert.equal(row.session_state, "failed");
    assert.equal(row.camera_slot_ids, '["wide","tele"]');
    assert.equal(row.active_slot_id, "tele");
    assert.equal(row.capture_mode, "match");
    assert.equal(row.failure_reason, "网络中断,等待续传");
  });

  it("媒体同步拒绝未知录制模式", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "u-mode", email: "mode@example.com", passwordHash: "h", nickname: "模式测试" });
    const token = c.authService.issueToken(user);

    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token}`).send({
      assets: [{ id: "bad-mode", title: "错误模式", captureMode: "unknown-mode" }],
    }).expect(400);
  });

  it("后台 token 配置后,错误/缺失 token 401,正确 token 200", async () => {
    const c = ctx();
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).get("/admin/media/dashboard").expect(401);
      await request(c.app).get("/admin/media/dashboard").set("x-admin-token", "wrong").expect(401);
      await request(c.app).get("/admin/media/dashboard").set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });

  it("App 只能拉取自己的 AI jobs,且后台 retry 后不会被旧 App 状态覆盖", async () => {
    const c = ctx();
    const u1 = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "用户一" });
    const u2 = c.database.createUser({ id: "u2", email: "u2@example.com", passwordHash: "h", nickname: "用户二" });
    const token1 = c.authService.issueToken(u1);
    const token2 = c.authService.issueToken(u2);
    const oldStamp = "2026-06-20T08:00:00.000Z";

    await request(c.app).get("/media/jobs").expect(401);

    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token1}`).send({
      aiJobs: [{ id: "job-u1", type: "shuttle_track", state: "failed", progress: 0, retryCount: 0, error: "旧失败", createdAt: oldStamp, updatedAt: oldStamp }],
    }).expect(200);
    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token2}`).send({
      aiJobs: [{ id: "job-u2", type: "court_detect", state: "completed", progress: 1, retryCount: 0, createdAt: oldStamp, updatedAt: oldStamp }],
    }).expect(200);

    await request(c.app).patch("/admin/media/ai-jobs/job-u1").send({ action: "retry" }).expect(200);

    const mine = await request(c.app).get("/media/jobs").set("Authorization", `Bearer ${token1}`).expect(200);
    const jobs = mine.body.data.jobs as Array<{ id: string; state: string; retry_count: number; error: string | null }>;
    assert.equal(jobs.length, 1);
    assert.equal(jobs[0].id, "job-u1");
    assert.equal(jobs[0].state, "queued");
    assert.equal(jobs[0].retry_count, 1);
    assert.equal(jobs[0].error, null);
    assert.ok(!jobs.some((j) => j.id === "job-u2"));

    // App 端若还没 pull 到后台 retry,下一次旧状态 push 不能把 queued 覆盖回 failed。
    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token1}`).send({
      aiJobs: [{ id: "job-u1", type: "shuttle_track", state: "failed", progress: 0, retryCount: 0, error: "旧失败", createdAt: oldStamp, updatedAt: oldStamp }],
    }).expect(200);

    const afterStalePush = await request(c.app).get("/media/jobs").set("Authorization", `Bearer ${token1}`).expect(200);
    assert.equal(afterStalePush.body.data.jobs[0].state, "queued");
    assert.equal(afterStalePush.body.data.jobs[0].retry_count, 1);
  });
});

describe("后台 AI 任务运维 PATCH /admin/media/ai-jobs/:id", () => {
  it("retry 失败任务 / cancel 进行中任务 / 非法动作 400 / 不允许状态 409 / 写审计 / 未知 404", async () => {
    const c = ctx();
    const u = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    c.database.syncMedia(u.id, {
      aiJobs: [
        { id: "failed-1", type: "highlight_cloud", state: "failed", error: "超时", retryCount: 0 },
        { id: "proc-1", type: "rally_segment", state: "processing", progress: 0.5 },
        { id: "done-1", type: "court_detect", state: "completed", progress: 1 },
      ],
    });

    await request(c.app).patch("/admin/media/ai-jobs/does-not-exist").send({ action: "retry" }).expect(404);
    await request(c.app).patch("/admin/media/ai-jobs/failed-1").send({ action: "foo" }).expect(400);

    // retry 失败任务 → queued + retry_count+1 + 清错误。
    const r = await request(c.app).patch("/admin/media/ai-jobs/failed-1").send({ action: "retry" }).expect(200);
    assert.equal(r.body.data.job.state, "queued");
    const job1 = c.database.getMediaAIJob("failed-1")!;
    assert.equal(job1.state, "queued");
    assert.equal(job1.retry_count, 1);

    // retry 进行中任务 → 409;cancel 进行中任务 → cancelled;cancel 已完成 → 409。
    await request(c.app).patch("/admin/media/ai-jobs/proc-1").send({ action: "retry" }).expect(409);
    await request(c.app).patch("/admin/media/ai-jobs/proc-1").send({ action: "cancel" }).expect(200);
    assert.equal(c.database.getMediaAIJob("proc-1")!.state, "cancelled");
    await request(c.app).patch("/admin/media/ai-jobs/done-1").send({ action: "cancel" }).expect(409);

    // 审计写入。
    const audit = c.database.listMediaAudit(100) as Array<{ action: string; subject_id: string }>;
    assert.ok(audit.some((a) => a.action === "aijob.retry" && a.subject_id === "failed-1"));
    assert.ok(audit.some((a) => a.action === "aijob.cancel" && a.subject_id === "proc-1"));
  });

  it("配置 token 后 无/错 token 401,正确 token 200", async () => {
    const c = ctx();
    const u = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    c.database.syncMedia(u.id, { aiJobs: [{ id: "failed-1", type: "highlight_cloud", state: "failed" }] });
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).patch("/admin/media/ai-jobs/failed-1").send({ action: "retry" }).expect(401);
      await request(c.app).patch("/admin/media/ai-jobs/failed-1").set("x-admin-token", "wrong").send({ action: "retry" }).expect(401);
      await request(c.app).patch("/admin/media/ai-jobs/failed-1").set("x-admin-token", "secret-token").send({ action: "retry" }).expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });
});

// 注:401 / 只返回本人 / admin retry→queued 已由上方 "App 只能拉取自己的 AI jobs" 覆盖;
// 此处补齐 admin cancel→cancelled 经 /media/jobs 的端到端断言。
describe("App 拉回 AI 任务状态 · 取消同步", () => {
  it("admin cancel 进行中任务后,用户 /media/jobs 看到 cancelled", async () => {
    const c = ctx();
    const u = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    const token = c.authService.issueToken(u);
    c.database.syncMedia(u.id, { aiJobs: [{ id: "proc-1", type: "rally_segment", state: "processing", progress: 0.5 }] });

    await request(c.app).patch("/admin/media/ai-jobs/proc-1").send({ action: "cancel" }).expect(200);

    const res = await request(c.app).get("/media/jobs").set("Authorization", `Bearer ${token}`).expect(200);
    const job = (res.body.data.jobs as Array<{ id: string; state: string }>).find((j) => j.id === "proc-1");
    assert.equal(job!.state, "cancelled");
  });
});

describe("发布证据归档 /admin/media/release-evidence", () => {
  it("POST 落库 + GET 列出;入库前再脱敏,token/API key 不进存档", async () => {
    const c = ctx();
    const rawText = [
      "Kwils 媒体发布证据",
      "结论: READY",
      "KWILS_ADMIN_INTERNAL_TOKEN=sk-supersecrettoken1234567890",
      "x-admin-token: abcdefghijklmnopqrstuvwxyz123456",
      "Authorization: Bearer verysecretbearertoken999",
    ].join("\n");

    const created = await request(c.app)
      .post("/admin/media/release-evidence")
      .send({
        operator: "QA 值班",
        environment: "prod-cn",
        conclusion: "READY",
        ready: true,
        blockers: [],
        warnings: ["实时事件未配置"],
        evidenceText: rawText,
      })
      .expect(201);

    const archive = created.body.data.archive as {
      id: string; conclusion: string; ready: number; warning_count: number; evidence_text: string;
    };
    assert.ok(archive.id);
    assert.equal(archive.conclusion, "READY");
    assert.equal(archive.ready, 1);
    assert.equal(archive.warning_count, 1);
    // 服务端再脱敏:原始 token 一律不入库。
    assert.ok(!archive.evidence_text.includes("sk-supersecrettoken1234567890"));
    assert.ok(!archive.evidence_text.includes("abcdefghijklmnopqrstuvwxyz123456"));
    assert.ok(!archive.evidence_text.includes("verysecretbearertoken999"));
    assert.ok(archive.evidence_text.includes("KWILS_ADMIN_INTERNAL_TOKEN=<redacted>"));

    const list = await request(c.app).get("/admin/media/release-evidence").expect(200);
    const archives = list.body.data.archives as Array<{ id: string }>;
    assert.equal(archives.length, 1);
    assert.equal(archives[0].id, archive.id);
  });

  it("缺证据文本 400;非法结论 400", async () => {
    const c = ctx();
    await request(c.app).post("/admin/media/release-evidence").send({ conclusion: "READY" }).expect(400);
    await request(c.app).post("/admin/media/release-evidence").send({ conclusion: "MAYBE", evidenceText: "x" }).expect(400);
  });

  it("GET by id 读取单条归档;未知 id 404", async () => {
    const c = ctx();
    const created = await request(c.app)
      .post("/admin/media/release-evidence")
      .send({ conclusion: "READY_WITH_WARNINGS", evidenceText: "单条详情证据", warnings: ["提醒一"] })
      .expect(201);
    const id = (created.body.data.archive as { id: string }).id;

    const got = await request(c.app).get(`/admin/media/release-evidence/${id}`).expect(200);
    const row = got.body.data.archive as { id: string; conclusion: string; evidence_text: string; summary_json: string };
    assert.equal(row.id, id);
    assert.equal(row.conclusion, "READY_WITH_WARNINGS");
    assert.ok(row.evidence_text.includes("单条详情证据"));
    assert.deepEqual(JSON.parse(row.summary_json).warnings, ["提醒一"]);

    await request(c.app).get("/admin/media/release-evidence/does-not-exist").expect(404);
  });

  it("GET by id 配置 token 后 无/错 token 401,正确 token 200", async () => {
    const c = ctx();
    const created = await request(c.app)
      .post("/admin/media/release-evidence")
      .send({ conclusion: "BLOCKED", evidenceText: "守卫测试证据" })
      .expect(201);
    const id = (created.body.data.archive as { id: string }).id;

    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).get(`/admin/media/release-evidence/${id}`).expect(401);
      await request(c.app).get(`/admin/media/release-evidence/${id}`).set("x-admin-token", "wrong").expect(401);
      await request(c.app).get(`/admin/media/release-evidence/${id}`).set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });

  async function createArchive(c: ReturnType<typeof ctx>): Promise<string> {
    const created = await request(c.app)
      .post("/admin/media/release-evidence")
      .send({ conclusion: "READY", ready: true, evidenceText: "审批用证据正文" })
      .expect(201);
    return (created.body.data.archive as { id: string }).id;
  }

  it("PATCH review:accepted 成功写入 reviewer/decision/reviewed_at,并回读", async () => {
    const c = ctx();
    const id = await createArchive(c);

    const reviewed = await request(c.app)
      .patch(`/admin/media/release-evidence/${id}/review`)
      .send({ reviewer: "发布经理", decision: "accepted" })
      .expect(200);
    const row = reviewed.body.data.archive as { review_decision: string; reviewer: string; reviewed_at: string };
    assert.equal(row.review_decision, "accepted");
    assert.equal(row.reviewer, "发布经理");
    assert.ok(row.reviewed_at.length > 0);

    const got = await request(c.app).get(`/admin/media/release-evidence/${id}`).expect(200);
    assert.equal((got.body.data.archive as { review_decision: string }).review_decision, "accepted");
  });

  it("PATCH review:rejected/needs_changes 缺 note 400;reviewer 缺失 400;非法 decision 400", async () => {
    const c = ctx();
    const id = await createArchive(c);

    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "X", decision: "rejected" }).expect(400);
    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "X", decision: "needs_changes", note: "  " }).expect(400);
    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ decision: "accepted" }).expect(400);
    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "X", decision: "approved" }).expect(400);

    // 带 note 的退回是合法的。
    const ok = await request(c.app)
      .patch(`/admin/media/release-evidence/${id}/review`)
      .send({ reviewer: "发布经理", decision: "rejected", note: "证据不足,需补真机 QA" })
      .expect(200);
    assert.equal((ok.body.data.archive as { review_decision: string }).review_decision, "rejected");
  });

  it("PATCH review 未知 id 404", async () => {
    const c = ctx();
    await request(c.app)
      .patch("/admin/media/release-evidence/does-not-exist/review")
      .send({ reviewer: "X", decision: "accepted" })
      .expect(404);
  });

  it("PATCH review 配置 token 后 无/错 token 401,正确 token 200", async () => {
    const c = ctx();
    const id = await createArchive(c);
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "X", decision: "accepted" }).expect(401);
      await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).set("x-admin-token", "wrong").send({ reviewer: "X", decision: "accepted" }).expect(401);
      await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).set("x-admin-token", "secret-token").send({ reviewer: "X", decision: "accepted" }).expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });

  it("每次 review 追加一条历史;GET reviews 按时间倒序返回", async () => {
    const c = ctx();
    const id = await createArchive(c);

    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "审核A", decision: "needs_changes", note: "先补真机 QA" }).expect(200);
    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "审核B", decision: "accepted" }).expect(200);

    const list = await request(c.app).get(`/admin/media/release-evidence/${id}/reviews`).expect(200);
    const reviews = list.body.data.reviews as Array<{ reviewer: string; decision: string; created_at: string }>;
    assert.equal(reviews.length, 2);
    // 最新在前:最后一次是 accepted。
    assert.equal(reviews[0].decision, "accepted");
    assert.equal(reviews[0].reviewer, "审核B");
    assert.equal(reviews[1].decision, "needs_changes");
    assert.ok(reviews[0].created_at >= reviews[1].created_at);

    // 最新快照与门禁同步更新。
    const got = await request(c.app).get(`/admin/media/release-evidence/${id}`).expect(200);
    assert.equal((got.body.data.archive as { review_decision: string }).review_decision, "accepted");
  });

  it("GET reviews 未知 id 404", async () => {
    const c = ctx();
    await request(c.app).get("/admin/media/release-evidence/does-not-exist/reviews").expect(404);
  });

  it("GET reviews 配置 token 后 无/错 token 401,正确 token 200", async () => {
    const c = ctx();
    const id = await createArchive(c);
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).get(`/admin/media/release-evidence/${id}/reviews`).expect(401);
      await request(c.app).get(`/admin/media/release-evidence/${id}/reviews`).set("x-admin-token", "wrong").expect(401);
      await request(c.app).get(`/admin/media/release-evidence/${id}/reviews`).set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });

  it("accepted evidence gate:无 accepted 时 hasAccepted=false;接受后 true", async () => {
    const c = ctx();
    const id = await createArchive(c);

    const before = await request(c.app).get("/admin/media/release-evidence-gate").expect(200);
    assert.equal(before.body.data.hasAccepted, false);
    assert.equal(before.body.data.acceptedCount, 0);

    // 仅退回不应解锁门禁。
    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "X", decision: "rejected", note: "证据不足" }).expect(200);
    const stillBlocked = await request(c.app).get("/admin/media/release-evidence-gate").expect(200);
    assert.equal(stillBlocked.body.data.hasAccepted, false);

    // 接受后门禁满足。
    await request(c.app).patch(`/admin/media/release-evidence/${id}/review`).send({ reviewer: "发布经理", decision: "accepted" }).expect(200);
    const after = await request(c.app).get("/admin/media/release-evidence-gate").expect(200);
    assert.equal(after.body.data.hasAccepted, true);
    assert.equal(after.body.data.acceptedCount, 1);
  });

  it("GET gate 配置 token 后 无/错 token 401,正确 token 200", async () => {
    const c = ctx();
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).get("/admin/media/release-evidence-gate").expect(401);
      await request(c.app).get("/admin/media/release-evidence-gate").set("x-admin-token", "wrong").expect(401);
      await request(c.app).get("/admin/media/release-evidence-gate").set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });

  it("配置 token 后 无/错 token 401,正确 token 200/201", async () => {
    const c = ctx();
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).get("/admin/media/release-evidence").expect(401);
      await request(c.app).post("/admin/media/release-evidence").send({ conclusion: "BLOCKED", evidenceText: "x" }).expect(401);
      await request(c.app)
        .post("/admin/media/release-evidence")
        .set("x-admin-token", "secret-token")
        .send({ conclusion: "BLOCKED", evidenceText: "证据正文" })
        .expect(201);
      await request(c.app).get("/admin/media/release-evidence").set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });
});
