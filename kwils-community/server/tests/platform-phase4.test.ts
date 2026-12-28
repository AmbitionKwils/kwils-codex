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

const directories: string[] = [];
afterEach(() => directories.splice(0).forEach((directory) => fs.rmSync(directory, { recursive: true, force: true })));

function context(databasePath = ":memory:") {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-platform4-"));
  directories.push(directory);
  const database = new KwilsDatabase(databasePath);
  const authService = new AuthService("phase4-test", 3600);
  const app = createApp({
    database,
    authService,
    videoStorage: new LocalVideoStorage(directory),
    newsService: { async list() { return []; } }
  });
  const user = database.createUser({ id: "phase4-user", email: "p4@example.com", passwordHash: "h", nickname: "P4" });
  return { app, database, token: authService.issueToken(user), userId: user.id };
}

describe("Profile Platform Phase 4", () => {
  it("runs schema migration idempotently without dropping persisted data", () => {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-migration4-"));
    directories.push(directory);
    const dbPath = path.join(directory, "kwils.sqlite");
    const first = new KwilsDatabase(dbPath);
    first.createUser({ id: "persisted-user", email: "persisted@example.com", passwordHash: "h", nickname: "Persisted" });
    assert.equal(first.schemaVersion(), 5);
    const reopened = new KwilsDatabase(dbPath);
    assert.equal(reopened.schemaVersion(), 5);
    assert.equal(reopened.findUserById("persisted-user")?.nickname, "Persisted");
  });

  it("keeps experimental flags disabled by default and telemetry idempotent", async () => {
    const c = context();
    const flags = await request(c.app).get("/config/feature-flags").expect(200);
    assert.deepEqual(flags.body.data.enabled, []);
    const event = {
      eventId: "10000000-0000-4000-8000-000000000001",
      schemaVersion: 1,
      name: "upload_failed",
      occurredAt: new Date().toISOString(),
      environment: "development",
      errorCode: "network_offline"
    };
    const first = await request(c.app).post("/telemetry/events").set("Authorization", `Bearer ${c.token}`).send(event).expect(200);
    const duplicate = await request(c.app).post("/telemetry/events").set("Authorization", `Bearer ${c.token}`).send(event).expect(200);
    assert.equal(first.body.data.accepted, true);
    assert.equal(duplicate.body.data.duplicate, true);
  });

  it("reports offline device facts and supports processing failure retry", async () => {
    const c = context();
    c.database.upsertDevice({ id: "edge-offline", name: "Offline Edge", status: "offline", capabilities: ["diagnostics"] });
    c.database.createDevicePairingChallenge({ deviceId: "edge-offline", code: "123456", expiresAt: new Date(Date.now() + 60_000).toISOString() });
    const paired = await request(c.app).post("/devices/pair").set("Authorization", `Bearer ${c.token}`)
      .send({ deviceId: "edge-offline", code: "123456" }).expect(201);
    const report = await request(c.app).get(`/devices/${paired.body.data.id}/diagnostics`)
      .set("Authorization", `Bearer ${c.token}`).expect(200);
    assert.equal(report.body.data.overallStatus, "issues_found");
    assert.equal(report.body.data.checks.find((check: any) => check.name === "connectivity").status, "issue");

    const video = c.database.createVideo({ userId: c.userId, title: "P4", courtName: "Court", durationSeconds: 1,
      storageFilename: "p4.mp4", mimeType: "video/mp4", sizeBytes: 1 });
    c.database.enqueueMediaPipeline({ userId: c.userId, videoId: video.id });
    const job = c.database.listActivityJobs(c.userId)[0] as any;
    assert.equal(c.database.failMediaProcessingJob(c.userId, String(job.id), "processor_unavailable"), true);
    assert.equal(c.database.retryMediaProcessingJob(c.userId, String(job.id)), true);
    const retried = c.database.listActivityJobs(c.userId)[0] as any;
    assert.equal(retried.status, "queued");
  });
});
