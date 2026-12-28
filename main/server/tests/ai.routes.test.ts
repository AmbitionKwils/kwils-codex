import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, describe, it } from "node:test";
import { promisify } from "node:util";
import request from "supertest";
import { AIService } from "../src/ai/ai.service.js";
import { AuthService } from "../src/auth/auth.service.js";
import { parseJSONObject, type AIProvider } from "../src/ai/deepseek.provider.js";
import { createApp } from "../src/app.js";
import { KwilsDatabase } from "../src/db/database.js";
import { LocalVideoStorage } from "../src/storage/local-video.storage.js";
import { AIExecutionRegistry } from "../src/ai/ai-execution-registry.js";

const execFileAsync = promisify(execFile);

const tokenIssuer = new AuthService("test-secret", 3600);
function bearer(userId = "ai-tester", email = `${userId}@example.com`): string {
  return `Bearer ${tokenIssuer.issueToken({ id: userId, email })}`;
}

class QueueProvider implements AIProvider {
  constructor(private readonly values: unknown[]) {}

  async generateJSON(): Promise<unknown> {
    return this.values.shift();
  }
}

const temporaryDirectories: string[] = [];

afterEach(() => {
  for (const directory of temporaryDirectories.splice(0)) {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

describe("AI routes", () => {
  it("returns a unified review summary response", async () => {
    const provider = new QueueProvider([{
      summary: "防守接杀需要更稳定的第一拍。",
      problems: ["反手过渡不稳定"],
      suggestions: ["加强反手多球训练"],
      nextTrainingFocus: "反手稳定性与防守接杀"
    }]);

    const response = await request(testApp(new AIService(provider)))
      .post("/api/ai/review-summary")
      .set("Authorization", bearer())
      .send({ text: "今天双打打了两小时，反手失误多。" })
      .expect(200);

    assert.equal(response.body.success, true);
    assert.equal(response.body.data.nextTrainingFocus, "反手稳定性与防守接杀");
    assert.equal(typeof response.body.requestId, "string");
  });

  it("rejects empty training text", async () => {
    const response = await request(testApp(new AIService(new QueueProvider([]))))
      .post("/api/ai/review-summary")
      .set("Authorization", bearer())
      .send({ text: "   " })
      .expect(400);

    assert.equal(response.body.success, false);
    assert.equal(response.body.error.code, "INVALID_REQUEST");
  });

  it("returns an editable video title", async () => {
    const response = await request(testApp(new AIService(new QueueProvider([{
      title: "双打最后一分，防守反击打出高光"
    }]))))
      .post("/api/ai/video-title")
      .set("Authorization", bearer())
      .send({ type: "match", tags: ["双打", "高光"], note: "最后一分连续防守反击得分。" })
      .expect(200);

    assert.equal(response.body.data.title, "双打最后一分，防守反击打出高光");
  });

  it("returns a community caption and hashtags", async () => {
    const response = await request(testApp(new AIService(new QueueProvider([{
      caption: "最后一分把防守顶住，终于等到反击机会。",
      hashtags: ["双打", "羽毛球高光"]
    }]))))
      .post("/api/ai/community-caption")
      .set("Authorization", bearer())
      .send({ title: "双打最后一分", tags: ["双打", "高光"], style: "young" })
      .expect(200);

    assert.equal(response.body.data.caption, "最后一分把防守顶住，终于等到反击机会。");
    assert.deepEqual(response.body.data.hashtags, ["双打", "羽毛球高光"]);
  });

  it("returns the first-stage structured DeepSeek text assistant result", async () => {
    const database = new KwilsDatabase(":memory:");
    const response = await request(testApp(new AIService(new QueueProvider([{
      review: {
        summary: "这次双打的防守韧性不错，但反手过渡仍需稳定。",
        problems: ["反手过渡拍质量不够"],
        suggestions: ["每次训练加 15 分钟反手接杀多球"],
        nextTrainingFocus: "反手接杀后的第二拍衔接"
      },
      title: "双打防守顶住后的反击复盘",
      caption: "今天这组球最值得回看的是防守后的第二拍选择。",
      hashtags: ["双打", "训练复盘"],
      trainingAdvice: ["先把反手接杀的落点稳定到中后场"]
    }])), database))
      .post("/api/ai/training-text-assistant")
      .set("Authorization", bearer())
      .send({
        trainingText: "今天双打反手失误多，防守接杀经常顶不到位。",
        videoType: "训练复盘",
        tags: ["双打", "反手"],
        style: "真实球场笔记"
      })
      .expect(200);

    assert.equal(response.body.data.title, "双打防守顶住后的反击复盘");
    assert.deepEqual(response.body.data.hashtags, ["双打", "训练复盘"]);
    assert.equal(response.body.data.review.nextTrainingFocus, "反手接杀后的第二拍衔接");
    assert.equal(response.body.data.jobStatus, "completed");
    assert.equal(typeof response.body.data.jobId, "string");

    const jobResponse = await request(testApp(new AIService(new QueueProvider([])), database))
      .get(`/api/ai/jobs/${response.body.data.jobId}`)
      .set("Authorization", bearer())
      .expect(200);

    assert.equal(jobResponse.body.data.id, response.body.data.jobId);
    assert.equal(jobResponse.body.data.kind, "training_text_assistant");
    assert.equal(jobResponse.body.data.status, "completed");
    assert.equal(jobResponse.body.data.result.title, "双打防守顶住后的反击复盘");
    assert.deepEqual(
      jobResponse.body.data.statusHistory.map((event: { status: string }) => event.status),
      ["queued", "processing", "completed"]
    );
  });

  it("only lets the owner read a job via GET /api/ai/jobs/:id", async () => {
    const database = new KwilsDatabase(":memory:");
    const ownerAuth = bearer();
    const snooperAuth = bearer("job-snooper", "job-snooper@example.com");

    const created = await request(testApp(new AIService(new QueueProvider([{
      summary: "防守接杀更稳了。",
      problems: ["反手过渡偏慢"],
      suggestions: ["增加反手多球"],
      nextTrainingFocus: "反手稳定性"
    }])), database))
      .post("/api/ai/review-summary")
      .set("Authorization", ownerAuth)
      .send({ text: "今天练了反手接杀。" })
      .expect(200);

    const jobId = created.body.data.jobId as string;
    assert.equal(typeof jobId, "string");

    // Owner can read their own job with full status history.
    const ownerView = await request(testApp(new AIService(new QueueProvider([])), database))
      .get(`/api/ai/jobs/${jobId}`)
      .set("Authorization", ownerAuth)
      .expect(200);
    assert.equal(ownerView.body.data.id, jobId);
    assert.equal(ownerView.body.data.kind, "review_summary");
    assert.equal(ownerView.body.data.status, "completed");
    assert.deepEqual(
      ownerView.body.data.statusHistory.map((event: { status: string }) => event.status),
      ["queued", "processing", "completed"]
    );

    // A different authenticated user must not read it, and must not learn it exists.
    const snooperView = await request(testApp(new AIService(new QueueProvider([])), database))
      .get(`/api/ai/jobs/${jobId}`)
      .set("Authorization", snooperAuth)
      .expect(404);
    assert.equal(snooperView.body.success, false);
    assert.equal(snooperView.body.error.code, "AI_JOB_NOT_FOUND");
  });

  it("lets the owner cancel an active job idempotently and hides it from other users", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const job = database.createAIJob({ userId: "ai-tester", kind: "video_analyze", input: {} });
    database.markAIJobProcessing(job.id);

    const first = await request(context.app)
      .post(`/api/ai/jobs/${job.id}/cancel`)
      .set("Authorization", bearer())
      .expect(200);
    assert.equal(first.body.data.job.status, "cancelled");
    assert.equal(first.body.data.alreadyCancelled, false);

    const second = await request(context.app)
      .post(`/api/ai/jobs/${job.id}/cancel`)
      .set("Authorization", bearer())
      .expect(200);
    assert.equal(second.body.data.alreadyCancelled, true);
    assert.deepEqual(
      database.aiJob(job.id)?.statusHistory.map((event) => event.status),
      ["queued", "processing", "cancelled"]
    );

    await request(context.app)
      .post(`/api/ai/jobs/${job.id}/cancel`)
      .set("Authorization", bearer("job-snooper"))
      .expect(404);
    assert.equal(database.listMediaAudit().some((entry: any) =>
      entry.action === "aijob.cancel" && entry.subject_id === job.id), true);
  });

  it("rejects cancellation after completion and never revives a cancelled job", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const completed = database.createAIJob({ userId: "ai-tester", kind: "court_detect", input: {} });
    database.markAIJobProcessing(completed.id);
    database.completeAIJob(completed.id, { ok: true });
    await request(context.app)
      .post(`/api/ai/jobs/${completed.id}/cancel`)
      .set("Authorization", bearer())
      .expect(409);

    const cancelled = database.createAIJob({ userId: "ai-tester", kind: "video_analyze", input: {} });
    database.markAIJobProcessing(cancelled.id);
    database.cancelAIJob(cancelled.id);
    database.completeAIJob(cancelled.id, { late: true });
    database.failAIJob(cancelled.id, "late failure");
    assert.equal(database.aiJob(cancelled.id)?.status, "cancelled");
    assert.equal(database.aiJob(cancelled.id)?.result, null);
  });

  it("aborts the registered execution signal for the owning user", () => {
    const registry = new AIExecutionRegistry();
    const signal = registry.begin("job-1", "owner");
    assert.equal(registry.cancel("job-1", "other"), false);
    assert.equal(signal.aborted, false);
    assert.equal(registry.cancel("job-1", "owner"), true);
    assert.equal(signal.aborted, true);
    registry.finish("job-1");
  });

  it("runs the real local video AI pipeline for uploaded recordings", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const videoId = await createUploadedFixtureVideo(database, context.storage);

    const courtResponse = await request(context.app)
      .post("/api/ai/court-detect")
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .send({ videoId })
      .expect(200);

    assert.equal(courtResponse.body.success, true);
    assert.equal(courtResponse.body.data.jobStatus, "completed");
    assert.equal(courtResponse.body.data.metadata.width, 320);
    assert.equal(courtResponse.body.data.metadata.height, 180);
    assert.equal(courtResponse.body.data.isCourtLikelyVisible, true);
    assert.equal(typeof courtResponse.body.data.jobId, "string");

    const framingResponse = await request(context.app)
      .post("/api/ai/framing-suggestion")
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .send({ videoId })
      .expect(200);

    assert.equal(framingResponse.body.data.jobStatus, "completed");
    assert.equal(framingResponse.body.data.metadata.width, 320);
    assert.equal(framingResponse.body.data.metadata.height, 180);
    assert.equal(framingResponse.body.data.metadata.durationSeconds > 0, true);
    assert.equal(typeof framingResponse.body.data.courtBounds.x, "number");
    assert.equal(typeof framingResponse.body.data.courtBounds.y, "number");
    assert.equal(typeof framingResponse.body.data.courtBounds.width, "number");
    assert.equal(typeof framingResponse.body.data.courtBounds.height, "number");
    assert.equal(framingResponse.body.data.courtBounds.width > 0, true);
    assert.equal(framingResponse.body.data.courtBounds.height > 0, true);
    assert.equal(typeof framingResponse.body.data.coverage, "number");
    assert.ok(framingResponse.body.data.coverage > 0);
    assert.ok(framingResponse.body.data.coverage <= 1);
    assert.ok(["left", "right", "hold"].includes(framingResponse.body.data.pan));
    assert.ok(["up", "down", "hold"].includes(framingResponse.body.data.tilt));
    assert.equal(typeof framingResponse.body.data.isCentered, "boolean");
    assert.equal(typeof framingResponse.body.data.isCourtFullyInFrame, "boolean");
    assert.equal(framingResponse.body.data.suitableForHighlights, true);
    assert.ok(framingResponse.body.data.suggestions.length >= 1);

    const framingMetadata = framingResponse.body.data.metadata as { width: number; height: number };
    const framingBounds = framingResponse.body.data.courtBounds as { x: number; y: number; width: number; height: number };
    const expectedCoverage = (framingBounds.width * framingBounds.height) / (framingMetadata.width * framingMetadata.height);
    assert.ok(Math.abs(framingResponse.body.data.coverage - expectedCoverage) < 0.000001);

    const frameCenter = { x: framingMetadata.width / 2, y: framingMetadata.height / 2 };
    const courtCenter = {
      x: framingBounds.x + framingBounds.width / 2,
      y: framingBounds.y + framingBounds.height / 2
    };
    const dx = courtCenter.x - frameCenter.x;
    const dy = courtCenter.y - frameCenter.y;
    assert.equal(framingResponse.body.data.isCentered, Math.abs(dx) < framingMetadata.width * 0.08 && Math.abs(dy) < framingMetadata.height * 0.08);
    assert.equal(
      framingResponse.body.data.isCourtFullyInFrame,
      framingBounds.x > 0
        && framingBounds.y > 0
        && framingBounds.x + framingBounds.width < framingMetadata.width
        && framingBounds.y + framingBounds.height < framingMetadata.height
    );

    const analysisResponse = await request(context.app)
      .post("/api/ai/video-analyze")
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .send({ videoId })
      .expect(200);

    assert.equal(analysisResponse.body.data.jobStatus, "completed");
    assert.match(analysisResponse.body.data.summary, /抽帧|运动强度/);
    assert.ok(analysisResponse.body.data.segments.length >= 1);
    assert.ok(analysisResponse.body.data.segments.some((segment: { segmentType: string }) => segment.segmentType === "highlight_candidate"));
    assert.ok(analysisResponse.body.data.motionPeaks.length >= 1);
    assert.ok(analysisResponse.body.data.eventCandidates.some((event: { type: string }) => event.type === "highlight_candidate"));
    assert.ok(analysisResponse.body.data.generatedTags.includes("AI视频理解"));
    assert.ok(["candidate", "not_detected"].includes(analysisResponse.body.data.recognitions.smash.status));
    assert.notEqual(analysisResponse.body.data.recognitions.smash.status, "requires_model");

    const editResponse = await request(context.app)
      .post("/api/ai/auto-edit")
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .send({ videoId, targetDurationSeconds: 15, title: "Test Match Highlight" })
      .expect(200);

    assert.equal(editResponse.body.data.jobStatus, "completed");
    assert.equal(editResponse.body.data.title, "Test Match Highlight");
    assert.equal(editResponse.body.data.requestedDurationSeconds, 15);
    assert.ok(editResponse.body.data.startSeconds >= 0);
    assert.equal(editResponse.body.data.render.titleBurnedIn, true);
    assert.equal(editResponse.body.data.render.matchFilterApplied, true);
    assert.equal(editResponse.body.data.exported.exists, true);
    assert.equal(fs.existsSync(editResponse.body.data.exported.clipPath), true);
    assert.equal(fs.existsSync(editResponse.body.data.exported.coverPath), true);
    assert.equal(editResponse.body.data.clip.status, "exported");

    const fileResponse = await request(context.app)
      .get(`/api/ai/highlight-clips/${editResponse.body.data.clip.id}/file`)
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .expect(200);

    assert.match(fileResponse.header["content-type"], /video\/mp4|application\/octet-stream/);
    assert.ok(fileResponse.body.length > 0);

    const jobResponse = await request(context.app)
      .get(`/api/ai/jobs/${editResponse.body.data.jobId}`)
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .expect(200);

    assert.equal(jobResponse.body.data.id, editResponse.body.data.jobId);
    assert.equal(jobResponse.body.data.kind, "auto_edit");
    assert.equal(jobResponse.body.data.status, "completed");
    assert.equal(jobResponse.body.data.result.exported.exists, true);
    assert.deepEqual(
      jobResponse.body.data.statusHistory.map((event: { status: string }) => event.status),
      ["queued", "processing", "completed"]
    );
  });

  it("serves the auto-edit highlight cover to the owner, hides it from others, and fails stably when the file is missing", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const videoId = await createUploadedFixtureVideo(database, context.storage);

    const editResponse = await request(context.app)
      .post("/api/ai/auto-edit")
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .send({ videoId, targetDurationSeconds: 15, title: "Cover Test Highlight" })
      .expect(200);

    const clipId = editResponse.body.data.clip.id as string;
    const coverPath = editResponse.body.data.exported.coverPath as string;
    assert.equal(typeof clipId, "string");
    assert.equal(fs.existsSync(coverPath), true);

    // Owner downloads the cover image inline.
    const coverResponse = await request(context.app)
      .get(`/api/ai/highlight-clips/${clipId}/cover`)
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .expect(200);
    assert.match(coverResponse.header["content-type"], /image\/jpeg|image\/png/);
    assert.ok(coverResponse.body.length > 0);

    // A different authenticated user must not learn the clip exists.
    await request(context.app)
      .get(`/api/ai/highlight-clips/${clipId}/cover`)
      .set("Authorization", bearer("someone-else", "someone-else@example.com"))
      .expect(404);

    // Unknown clip id is a 404 too, without leaking existence.
    await request(context.app)
      .get(`/api/ai/highlight-clips/${randomUUID()}/cover`)
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .expect(404);

    // When the local cover file is gone, the owner gets a stable 404 instead of a crash.
    fs.rmSync(coverPath, { force: true });
    const missing = await request(context.app)
      .get(`/api/ai/highlight-clips/${clipId}/cover`)
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .expect(404);
    assert.equal(missing.body.success, false);
    assert.equal(typeof missing.body.error.code, "string");
  });

  it("reuses the owner's exported AI highlight cover when uploading the selected clip for community publishing", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const videoId = await createUploadedFixtureVideo(database, context.storage);
    const ownerAuth = bearer("user-ai-video", "ai-video@example.com");

    const editResponse = await request(context.app)
      .post("/api/ai/auto-edit")
      .set("Authorization", ownerAuth)
      .send({ videoId, targetDurationSeconds: 15, title: "Community Cover Highlight" })
      .expect(200);

    const clipId = editResponse.body.data.clip.id as string;
    const sourceVideo = database.videoFile(videoId);
    assert.ok(sourceVideo);
    const uploadBytes = fs.readFileSync(context.storage.uploadedPath(sourceVideo.storage_filename));

    const upload = await request(context.app)
      .post("/videos/upload")
      .set("Authorization", ownerAuth)
      .set("Content-Type", "video/mp4")
      .set("x-video-title", encodeURIComponent("Community Cover Highlight"))
      .set("x-court-name", encodeURIComponent("Test Court"))
      .set("x-video-duration", "2")
      .set("x-highlight-clip-id", clipId)
      .send(uploadBytes)
      .expect(201);

    assert.equal(upload.body.data.hasCover, true);
    assert.equal(upload.body.data.coverPath, `/videos/${upload.body.data.id}/cover`);

    const highlightCover = await request(context.app)
      .get(`/api/ai/highlight-clips/${clipId}/cover`)
      .set("Authorization", ownerAuth)
      .expect(200);
    const communityCover = await request(context.app)
      .get(`/videos/${upload.body.data.id}/cover`)
      .expect(200);

    assert.deepEqual(communityCover.body, highlightCover.body);
  });

  it("returns local semantic video-understanding candidates from real frame motion", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const videoId = await createSemanticMotionFixtureVideo(database, context.storage);

    const response = await request(context.app)
      .post("/api/ai/video-analyze")
      .set("Authorization", bearer("user-ai-video", "ai-video@example.com"))
      .send({ videoId })
      .expect(200);

    const recognitions = response.body.data.recognitions as {
      smash: { status: string; confidence: number; evidence: string };
      defensiveCounter: { status: string; confidence: number; evidence: string };
      celebration: { status: string; confidence: number; evidence: string };
    };

    assert.equal(recognitions.smash.status, "candidate");
    assert.equal(recognitions.defensiveCounter.status, "candidate");
    assert.equal(recognitions.celebration.status, "candidate");
    assert.ok(recognitions.smash.confidence > 0);
    assert.ok(recognitions.defensiveCounter.confidence > 0);
    assert.ok(recognitions.celebration.confidence > 0);
    assert.match(recognitions.smash.evidence, /峰值|帧差/);
    assert.match(recognitions.defensiveCounter.evidence, /连续|峰值|转换/);
    assert.match(recognitions.celebration.evidence, /回落|静止|尾段/);

    const eventTypes = response.body.data.eventCandidates.map((event: { type: string }) => event.type);
    assert.ok(eventTypes.includes("smash_candidate"));
    assert.ok(eventTypes.includes("defensive_counter_candidate"));
    assert.ok(eventTypes.includes("celebration_candidate"));
    assert.ok(response.body.data.generatedTags.includes("杀球候选"));
    assert.ok(response.body.data.generatedTags.includes("防守反击候选"));
    assert.ok(response.body.data.generatedTags.includes("庆祝候选"));
  });

  it("rejects video AI for missing uploaded video without crashing", async () => {
    const database = new KwilsDatabase(":memory:");
    const app = testApp(new AIService(new QueueProvider([])), database);

    const response = await request(app)
      .post("/api/ai/video-analyze")
      .set("Authorization", bearer())
      .send({ videoId: randomUUID() })
      .expect(404);

    assert.equal(response.body.success, false);
    assert.equal(response.body.error.code, "VIDEO_NOT_FOUND");
  });

  it("fails the job with a queued->processing->failed history when the user's uploaded file is missing", async () => {
    const database = new KwilsDatabase(":memory:");
    const context = testContext(new AIService(new QueueProvider([])), database);
    const userId = "user-missing-file";
    database.createUser({
      id: userId,
      email: "missing-file@example.com",
      passwordHash: "test-hash",
      nickname: "Missing File"
    });
    // Insert a video row this user owns, but never write its backing file to disk.
    const video = database.createVideo({
      userId,
      title: "Missing file fixture",
      courtName: "Test Court",
      durationSeconds: 2,
      storageFilename: "missing-on-disk.mp4",
      mimeType: "video/mp4",
      sizeBytes: 1
    });

    const failure = await request(context.app)
      .post("/api/ai/video-analyze")
      .set("Authorization", bearer(userId, "missing-file@example.com"))
      .send({ jobId: "81937cae-8194-4db0-987b-d1b3e3248e9b", videoId: video.id })
      .expect(404);

    assert.equal(failure.body.success, false);
    assert.equal(failure.body.error.code, "VIDEO_FILE_NOT_FOUND");
    // The failed response must carry the job so the client can locate /jobs/:id.
    assert.equal(failure.body.data.job.id, "81937cae-8194-4db0-987b-d1b3e3248e9b");
    assert.equal(failure.body.data.job.kind, "video_analyze");
    assert.equal(failure.body.data.job.status, "failed");

    const jobId = failure.body.data.job.id as string;
    const jobResponse = await request(context.app)
      .get(`/api/ai/jobs/${jobId}`)
      .set("Authorization", bearer(userId, "missing-file@example.com"))
      .expect(200);

    assert.equal(jobResponse.body.data.id, jobId);
    assert.equal(jobResponse.body.data.kind, "video_analyze");
    assert.equal(jobResponse.body.data.status, "failed");
    assert.equal(typeof jobResponse.body.data.errorMessage, "string");
    assert.ok(jobResponse.body.data.errorMessage.length > 0);
    assert.deepEqual(
      jobResponse.body.data.statusHistory.map((event: { status: string }) => event.status),
      ["queued", "processing", "failed"]
    );
  });

  it("rejects malformed provider output without crashing", async () => {
    const response = await request(testApp(new AIService(new QueueProvider([{
      title: ""
    }]))))
      .post("/api/ai/video-title")
      .set("Authorization", bearer())
      .send({ type: "match", tags: ["双打"], note: "最后一分反击。" })
      .expect(502);

    assert.equal(response.body.error.code, "AI_INVALID_RESPONSE");
  });
});

function testApp(aiService: AIService, database = new KwilsDatabase(":memory:")) {
  return testContext(aiService, database).app;
}

function testContext(aiService: AIService, database = new KwilsDatabase(":memory:")) {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-ai-test-"));
  temporaryDirectories.push(directory);
  const storage = new LocalVideoStorage(directory);
  const app = createApp({
    aiService,
    database,
    authService: new AuthService("test-secret", 3600),
    videoStorage: storage,
    newsService: {
      async list() {
        return [];
      }
    }
  });
  // AI jobs are FK-bound to a real user (auth always maps to a registered user in
  // production). Seed the default bearer() user idempotently so token-only tests
  // can own the jobs they create.
  if (!database.findUserById("ai-tester")) {
    database.createUser({
      id: "ai-tester",
      email: "ai-tester@example.com",
      passwordHash: "test-hash",
      nickname: "AI Tester"
    });
  }
  return { app, database, storage, directory };
}

async function createUploadedFixtureVideo(
  database: KwilsDatabase,
  storage: LocalVideoStorage
): Promise<string> {
  const userId = "user-ai-video";
  database.createUser({
    id: userId,
    email: "ai-video@example.com",
    passwordHash: "test-hash",
    nickname: "AI Video"
  });
  const filename = "fixture-court.mp4";
  const filePath = storage.uploadedPath(filename);
  await execFileAsync("ffmpeg", [
    "-y",
    "-f", "lavfi",
    "-i", "color=c=green:s=320x180:d=2",
    "-f", "lavfi",
    "-i", "sine=frequency=880:duration=2",
    "-shortest",
    "-c:v", "libx264",
    "-pix_fmt", "yuv420p",
    "-c:a", "aac",
    filePath
  ]);
  const stats = fs.statSync(filePath);
  const video = database.createVideo({
    userId,
    title: "AI fixture",
    courtName: "Test Court",
    durationSeconds: 2,
    storageFilename: filename,
    mimeType: "video/mp4",
    sizeBytes: stats.size
  });
  return video.id;
}

async function createSemanticMotionFixtureVideo(
  database: KwilsDatabase,
  storage: LocalVideoStorage
): Promise<string> {
  const userId = "user-ai-video";
  database.createUser({
    id: userId,
    email: "ai-video@example.com",
    passwordHash: "test-hash",
    nickname: "AI Video"
  });
  const filename = "fixture-semantic-motion.mp4";
  const filePath = storage.uploadedPath(filename);
  await execFileAsync("ffmpeg", [
    "-y",
    "-f", "lavfi",
    "-i", "testsrc2=s=320x180:r=12:d=5",
    "-f", "lavfi",
    "-i", "color=c=green:s=320x180:r=12:d=4",
    "-filter_complex", "[0:v][1:v]concat=n=2:v=1:a=0[v]",
    "-map", "[v]",
    "-c:v", "libx264",
    "-pix_fmt", "yuv420p",
    filePath
  ]);
  const stats = fs.statSync(filePath);
  const video = database.createVideo({
    userId,
    title: "Semantic motion fixture",
    courtName: "Test Court",
    durationSeconds: 9,
    storageFilename: filename,
    mimeType: "video/mp4",
    sizeBytes: stats.size
  });
  return video.id;
}

describe("parseJSONObject", () => {
  it("accepts fenced JSON and surrounding model text", () => {
    assert.deepEqual(parseJSONObject("```json\n{\"title\":\"高光\"}\n```"), { title: "高光" });
    assert.deepEqual(parseJSONObject("结果如下：{\"title\":\"反击\"}。"), { title: "反击" });
  });
});
