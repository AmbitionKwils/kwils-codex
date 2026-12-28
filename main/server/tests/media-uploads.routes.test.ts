import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createHash, randomUUID } from "node:crypto";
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
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-upload-test-"));
  temporaryDirectories.push(directory);
  const database = new KwilsDatabase(":memory:");
  const authService = new AuthService("test-secret", 3600);
  const storage = new LocalVideoStorage(directory);
  const app = createApp({
    database, authService, videoStorage: storage,
    newsService: { async list() { return []; } },
  });
  return { app, database, authService };
}

describe("分片可续传上传 media-uploads routes", () => {
  it("initiate → 分片(可查续传)→ 缺片 409 → 补齐 → complete 组装成视频", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    const token = c.authService.issueToken(user);

    const data = Buffer.from("HELLO-KWILS-VIDEO-".repeat(1000)); // ~18KB
    const partSize = 8000;
    const parts: Buffer[] = [];
    for (let off = 0; off < data.length; off += partSize) parts.push(data.subarray(off, off + partSize));

    const checksum = createHash("sha256").update(data).digest("hex");
    const init = await request(c.app).post("/media/uploads/initiate").set("Authorization", `Bearer ${token}`)
      .send({ assetId: randomUUID(), contentIdentifier: checksum, checksumSHA256: checksum, fileName: "rec.mp4", totalBytes: data.length, partSize, title: "测试录像", courtName: "球场", durationSeconds: 12 })
      .expect(201);
    const uploadId = init.body.data.uploadId as string;
    assert.ok(uploadId);

    await request(c.app).put(`/media/uploads/${uploadId}/part/0`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(parts[0]).expect(200);

    const status = await request(c.app).get(`/media/uploads/${uploadId}`).set("Authorization", `Bearer ${token}`).expect(200);
    assert.deepEqual(status.body.data.receivedParts, [0]);

    // 缺分片时 complete → 409。
    await request(c.app).post(`/media/uploads/${uploadId}/complete`).set("Authorization", `Bearer ${token}`)
      .send({ totalParts: parts.length, checksumSHA256: checksum }).expect(409);

    for (let i = 1; i < parts.length; i++) {
      await request(c.app).put(`/media/uploads/${uploadId}/part/${i}`).set("Authorization", `Bearer ${token}`)
        .set("Content-Type", "application/octet-stream").send(parts[i]).expect(200);
    }

    const done = await request(c.app).post(`/media/uploads/${uploadId}/complete`).set("Authorization", `Bearer ${token}`)
      .send({ totalParts: parts.length, checksumSHA256: checksum }).expect(201);
    assert.ok(done.body.data.videoId);
    assert.equal(done.body.data.integrityVerified, true);

    // 会话已清理:再查 404。
    await request(c.app).get(`/media/uploads/${uploadId}`).set("Authorization", `Bearer ${token}`).expect(404);
    const abortCompleted = await request(c.app).post(`/media/uploads/${uploadId}/abort`)
      .set("Authorization", `Bearer ${token}`).expect(409);
    assert.equal(abortCompleted.body.error.code, "UPLOAD_ALREADY_COMPLETED");
    assert.equal(c.database.listMediaAudit().some((entry: any) =>
      entry.action === "upload.complete" && entry.subject_id === uploadId), true);
  });

  it("未登录 401;非本人 403;abort 清理后 404", async () => {
    const c = ctx();
    const u1 = c.database.createUser({ id: "ua", email: "ua@example.com", passwordHash: "h", nickname: "A" });
    const u2 = c.database.createUser({ id: "ub", email: "ub@example.com", passwordHash: "h", nickname: "B" });
    const t1 = c.authService.issueToken(u1);
    const t2 = c.authService.issueToken(u2);

    await request(c.app).post("/media/uploads/initiate").send({ fileName: "x.mp4", totalBytes: 100 }).expect(401);

    const checksum = createHash("sha256").update(Buffer.alloc(100)).digest("hex");
    const init = await request(c.app).post("/media/uploads/initiate").set("Authorization", `Bearer ${t1}`)
      .send({ assetId: randomUUID(), contentIdentifier: checksum, checksumSHA256: checksum, fileName: "x.mp4", totalBytes: 100 }).expect(201);
    const id = init.body.data.uploadId as string;

    await request(c.app).get(`/media/uploads/${id}`).set("Authorization", `Bearer ${t2}`).expect(403);
    const firstAbort = await request(c.app).post(`/media/uploads/${id}/abort`).set("Authorization", `Bearer ${t1}`).expect(200);
    assert.equal(firstAbort.body.data.alreadyAborted, false);
    const repeatedAbort = await request(c.app).post(`/media/uploads/${id}/abort`).set("Authorization", `Bearer ${t1}`).expect(200);
    assert.equal(repeatedAbort.body.data.alreadyAborted, true);
    await request(c.app).post(`/media/uploads/${id}/abort`).set("Authorization", `Bearer ${t2}`).expect(403);
    await request(c.app).get(`/media/uploads/${id}`).set("Authorization", `Bearer ${t1}`).expect(404);
    assert.equal(c.database.listMediaAudit().filter((entry: any) =>
      entry.action === "upload.abort" && entry.subject_id === id).length, 1);
  });

  it("拒绝错误分片大小、越界分片和 totalParts 不匹配", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    const token = c.authService.issueToken(user);

    const checksum = createHash("sha256").update(Buffer.from("1234567890")).digest("hex");
    const init = await request(c.app).post("/media/uploads/initiate").set("Authorization", `Bearer ${token}`)
      .send({ assetId: randomUUID(), contentIdentifier: checksum, checksumSHA256: checksum, fileName: "strict.mp4", totalBytes: 10, partSize: 4, title: "严格校验录像" })
      .expect(201);
    const id = init.body.data.uploadId as string;

    await request(c.app).put(`/media/uploads/${id}/part/0`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(Buffer.from("bad")).expect(400);
    await request(c.app).put(`/media/uploads/${id}/part/3`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(Buffer.from("xxxx")).expect(400);

    await request(c.app).put(`/media/uploads/${id}/part/0`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(Buffer.from("1234")).expect(200);
    await request(c.app).put(`/media/uploads/${id}/part/1`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(Buffer.from("5678")).expect(200);
    await request(c.app).put(`/media/uploads/${id}/part/2`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(Buffer.from("90")).expect(200);

    await request(c.app).post(`/media/uploads/${id}/complete`).set("Authorization", `Bearer ${token}`)
      .send({ totalParts: 2, checksumSHA256: checksum }).expect(400);
    await request(c.app).post(`/media/uploads/${id}/complete`).set("Authorization", `Bearer ${token}`)
      .send({ totalParts: 3, checksumSHA256: checksum }).expect(201);
  });

  it("reuses one active upload per asset and rejects checksum mismatch", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "dedupe", email: "dedupe@example.com", passwordHash: "h", nickname: "D" });
    const token = c.authService.issueToken(user);
    const data = Buffer.from("integrity");
    const checksum = createHash("sha256").update(data).digest("hex");
    const assetId = randomUUID();
    const body = { assetId, contentIdentifier: checksum, checksumSHA256: checksum, fileName: "d.mp4", totalBytes: data.length, partSize: data.length };
    const first = await request(c.app).post("/media/uploads/initiate").set("Authorization", `Bearer ${token}`).send(body).expect(201);
    const retry = await request(c.app).post("/media/uploads/initiate").set("Authorization", `Bearer ${token}`).send(body).expect(200);
    assert.equal(retry.body.data.uploadId, first.body.data.uploadId);
    await request(c.app).put(`/media/uploads/${first.body.data.uploadId}/part/0`).set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "application/octet-stream").send(data).expect(200);
    await request(c.app).post(`/media/uploads/${first.body.data.uploadId}/complete`).set("Authorization", `Bearer ${token}`)
      .send({ totalParts: 1, checksumSHA256: "0".repeat(64) }).expect(422);
  });
});
