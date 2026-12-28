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

describe("Profile Phase 3 routes", () => {
  it("rejects wrong and expired pairing codes, pairs once, reports offline, and revokes", async () => {
    const context = testContext();
    const account = createAccount(context, "device-owner");
    context.database.upsertDevice({
      id: "edge-court-01",
      name: "Court Edge",
      model: "Edge One",
      firmwareVersion: "1.0.0",
      status: "online",
      capabilities: ["record", "diagnostics"]
    });
    context.database.createDevicePairingChallenge({
      deviceId: "edge-court-01",
      code: "123456",
      expiresAt: new Date(Date.now() + 60_000).toISOString()
    });

    await request(context.app)
      .post("/devices/pair")
      .set("Authorization", `Bearer ${account.token}`)
      .send({ deviceId: "edge-court-01", code: "000000" })
      .expect(401);

    context.database.createDevicePairingChallenge({
      deviceId: "edge-court-01",
      code: "654321",
      expiresAt: new Date(Date.now() - 1_000).toISOString()
    });
    await request(context.app)
      .post("/devices/pair")
      .set("Authorization", `Bearer ${account.token}`)
      .send({ deviceId: "edge-court-01", code: "654321" })
      .expect(410);

    context.database.createDevicePairingChallenge({
      deviceId: "edge-court-01",
      code: "123456",
      expiresAt: new Date(Date.now() + 60_000).toISOString()
    });
    const paired = await request(context.app)
      .post("/devices/pair")
      .set("Authorization", `Bearer ${account.token}`)
      .send({ deviceId: "edge-court-01", code: "123456", nickname: "一号场" })
      .expect(201);
    assert.equal(paired.body.data.status, "paired");
    assert.equal(paired.body.data.device.model, "Edge One");

    context.database.upsertDevice({ id: "edge-court-01", name: "Court Edge", status: "offline" });
    const devices = await request(context.app).get("/devices").set("Authorization", `Bearer ${account.token}`).expect(200);
    assert.equal(devices.body.data[0].status, "offline");

    const revoked = await request(context.app)
      .delete(`/devices/${paired.body.data.id}`)
      .set("Authorization", `Bearer ${account.token}`)
      .expect(200);
    assert.equal(revoked.body.data.status, "revoked");
  });

  it("keeps recordings private by default and persists explicit privacy and AI consent", async () => {
    const context = testContext();
    const account = createAccount(context, "privacy-owner");

    const defaults = await request(context.app)
      .get("/user/privacy-preferences")
      .set("Authorization", `Bearer ${account.token}`)
      .expect(200);
    assert.equal(defaults.body.data.defaultRecordingVisibility, "private");
    assert.equal(defaults.body.data.allowAnalysis, false);

    const updated = await request(context.app)
      .put("/user/privacy-preferences")
      .set("Authorization", `Bearer ${account.token}`)
      .send({
        defaultRecordingVisibility: "private",
        autoCloudUpload: true,
        allowAnalysis: false,
        allowCommunityReuse: false,
        locationSharing: false,
        analyticsConsent: true
      })
      .expect(200);
    assert.equal(updated.body.data.autoCloudUpload, true);
    assert.equal(updated.body.data.allowAnalysis, false);
  });

  it("aggregates only persisted media facts and returns an honest empty summary", async () => {
    const context = testContext();
    const account = createAccount(context, "sports-owner");
    const summary = await request(context.app)
      .get("/user/sports-summary?range=30d")
      .set("Authorization", `Bearer ${account.token}`)
      .expect(200);
    assert.equal(summary.body.data.sessionCount, 0);
    assert.equal(summary.body.data.totalDuration, 0);
    assert.equal(summary.body.data.highlightCount, 0);
    assert.equal(summary.body.data.movementMetrics, null);
    assert.deepEqual(summary.body.data.recentActivity, []);

    context.database.syncMedia(account.userId, {
      assets: [{
        id: "sports-session-recent",
        title: "Real training",
        durationSeconds: 120,
        sessionState: "local_saved",
        createdAt: new Date(Date.now() - 86_400_000).toISOString()
      }, {
        id: "sports-session-old",
        title: "Old training",
        durationSeconds: 300,
        sessionState: "local_saved",
        createdAt: new Date(Date.now() - 120 * 86_400_000).toISOString()
      }]
    });

    const populated = await request(context.app)
      .get("/user/sports-summary?range=30d")
      .set("Authorization", `Bearer ${account.token}`)
      .expect(200);
    assert.equal(populated.body.data.sessionCount, 1);
    assert.equal(populated.body.data.totalDuration, 120);
    assert.equal(populated.body.data.highlightCount, 0);
    assert.equal(populated.body.data.recentActivity[0].sessionId, "sports-session-recent");
    assert.equal(populated.body.data.trend.length, 1);
  });

  it("deleting a post preserves its recording and recording deletion requires dependency confirmation", async () => {
    const context = testContext();
    const account = createAccount(context, "media-owner");
    const video = context.database.createVideo({
      userId: account.userId,
      title: "Private recording",
      courtName: "Court 1",
      durationSeconds: 30,
      storageFilename: "private-recording.mp4",
      mimeType: "video/mp4",
      sizeBytes: 100
    });
    context.database.enqueueMediaPipeline({ userId: account.userId, videoId: video.id });
    context.database.completeCommunityRendition(
      account.userId,
      video.id,
      "test-worker-v1",
      { hlsManifestPath: "master.m3u8", proxyPath: "proxy.mp4" }
    );
    const post = context.database.createPost({
      userId: account.userId,
      title: "Published clip",
      content: "Real post",
      category: "training",
      videoId: video.id,
      mediaVariant: "community_playback"
    });
    const job = context.database.createAIJob({
      userId: account.userId,
      videoId: video.id,
      kind: "auto_edit",
      status: "completed",
      input: { videoId: video.id }
    });
    const highlightFilename = "derived-highlight.mp4";
    const highlightCoverFilename = "derived-highlight-cover.jpg";
    context.database.createHighlightClip({
      videoId: video.id,
      jobId: job.id,
      title: "Derived highlight",
      durationSeconds: 8,
      storageFilename: highlightFilename,
      coverFilename: highlightCoverFilename,
      status: "exported"
    });
    fs.writeFileSync(context.storage.aiExportPath(highlightFilename), "highlight");
    fs.writeFileSync(context.storage.aiExportPath(highlightCoverFilename), "cover");

    await request(context.app)
      .delete(`/media/${video.id}`)
      .set("Authorization", `Bearer ${account.token}`)
      .expect(409);
    assert.ok(context.database.videoFile(video.id));

    await request(context.app)
      .delete(`/posts/${post.id}`)
      .set("Authorization", `Bearer ${account.token}`)
      .expect(200);
    assert.ok(context.database.videoFile(video.id));

    await request(context.app)
      .delete(`/media/${video.id}`)
      .set("Authorization", `Bearer ${account.token}`)
      .expect(200);
    assert.equal(context.database.videoFile(video.id), undefined);
    assert.equal(fs.existsSync(context.storage.aiExportPath(highlightFilename)), false);
    assert.equal(fs.existsSync(context.storage.aiExportPath(highlightCoverFilename)), false);
  });

  it("exposes export as not implemented and keeps all Profile Phase 3 routes authenticated", async () => {
    const context = testContext();
    await request(context.app).get("/devices").expect(401);
    await request(context.app).get("/user/sports-summary").expect(401);
    await request(context.app).get("/user/privacy-preferences").expect(401);

    const account = createAccount(context, "export-owner");
    const job = await request(context.app)
      .post("/user/data-exports")
      .set("Authorization", `Bearer ${account.token}`)
      .send({ scopes: ["profile", "sessions_metadata", "posts", "analytics_metadata"] })
      .expect(202);
    assert.equal(job.body.data.state, "not_implemented");
    assert.match(job.body.data.message, /尚未实现/);
  });

  it("completes account deletion only after owned files are cleaned", async () => {
    const context = testContext();
    const account = createAccount(context, "deletion-owner");
    context.database.createVideo({
      userId: account.userId,
      title: "Delete with account",
      courtName: "Court 1",
      durationSeconds: 12,
      storageFilename: "account-delete.mp4",
      mimeType: "video/mp4",
      sizeBytes: 64
    });
    fs.writeFileSync(context.storage.uploadedPath("account-delete.mp4"), "recording");

    const response = await request(context.app)
      .post("/user/account/deletion")
      .set("Authorization", `Bearer ${account.token}`)
      .send({ confirm: true })
      .expect(200);

    assert.equal(response.body.data.state, "completed");
    assert.equal(context.database.findUserById(account.userId), undefined);
    assert.equal(fs.existsSync(context.storage.uploadedPath("account-delete.mp4")), false);
  });
});

function testContext() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-profile-phase3-"));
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
  return { app, database, authService, storage };
}

function createAccount(context: ReturnType<typeof testContext>, id: string) {
  const user = context.database.createUser({
    id,
    email: `${id}@example.com`,
    passwordHash: "test-hash",
    nickname: id
  });
  return { userId: user.id, token: context.authService.issueToken(user) };
}
