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
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-storage-test-"));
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

const QUOTA = 2 * 1024 * 1024 * 1024;

describe("云空间 storage routes", () => {
  it("用量统计 / 图片上传 / 列表 / 取流 / 删除 全链路", async () => {
    const context = ctx();
    const user = context.database.createUser({ id: "cloud-user", email: "cloud@example.com", passwordHash: "h", nickname: "云空间用户" });
    const token = context.authService.issueToken(user);

    // 未登录 401
    await request(context.app).get("/storage/usage").expect(401);

    // 初始用量 0 / 2GB
    const usage0 = await request(context.app).get("/storage/usage").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(usage0.body.data.totalBytes, 0);
    assert.equal(usage0.body.data.quotaBytes, QUOTA);
    assert.equal(usage0.body.data.availableBytes, QUOTA);

    // 上传一张图片
    const imageBytes = Buffer.from("fake-png-bytes-1234567890");
    const up = await request(context.app)
      .post("/storage/images")
      .set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "image/png")
      .set("x-file-title", encodeURIComponent("我的截图"))
      .send(imageBytes)
      .expect(201);
    assert.equal(up.body.data.type, "image");
    assert.equal(up.body.data.title, "我的截图");
    assert.equal(up.body.data.sizeBytes, imageBytes.length);
    const imageId = up.body.data.id as string;

    // 统一列表含该图片
    const files = await request(context.app).get("/storage/files").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(files.body.data.files.length, 1);
    assert.equal(files.body.data.files[0].id, imageId);
    assert.equal(files.body.data.files[0].type, "image");

    // 取图片内容(owner-only)
    const got = await request(context.app).get(`/storage/images/${imageId}`).set("Authorization", `Bearer ${token}`).expect(200);
    assert.deepEqual(got.body, imageBytes);

    // 用量更新
    const usage1 = await request(context.app).get("/storage/usage").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(usage1.body.data.fileBytes, imageBytes.length);
    assert.equal(usage1.body.data.totalBytes, imageBytes.length);
    assert.equal(usage1.body.data.fileCount, 1);

    // 删除
    await request(context.app).delete(`/storage/files/${imageId}`).set("Authorization", `Bearer ${token}`).expect(200);
    const filesAfter = await request(context.app).get("/storage/files").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(filesAfter.body.data.files.length, 0);
    const usage2 = await request(context.app).get("/storage/usage").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(usage2.body.data.totalBytes, 0);
  });

  it("视频也计入云空间用量,并参与统一列表与删除", async () => {
    const context = ctx();
    const user = context.database.createUser({ id: "cloud-user-2", email: "cloud2@example.com", passwordHash: "h", nickname: "用户2" });
    const token = context.authService.issueToken(user);
    const video = context.database.createVideo({
      userId: user.id, title: "周末双打", courtName: "3号场", durationSeconds: 12,
      storageFilename: "v.mp4", mimeType: "video/mp4", sizeBytes: 5_000_000
    });

    const usage = await request(context.app).get("/storage/usage").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(usage.body.data.videoBytes, 5_000_000);
    assert.equal(usage.body.data.totalBytes, 5_000_000);

    const files = await request(context.app).get("/storage/files").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(files.body.data.files.length, 1);
    assert.equal(files.body.data.files[0].type, "video");
    assert.equal(files.body.data.files[0].id, video.id);

    // 统一删除接口可删视频
    await request(context.app).delete(`/storage/files/${video.id}`).set("Authorization", `Bearer ${token}`).expect(200);
    const usageAfter = await request(context.app).get("/storage/usage").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(usageAfter.body.data.totalBytes, 0);
  });

  it("超出 2GB 配额时拒绝上传(413)", async () => {
    const context = ctx();
    const user = context.database.createUser({ id: "cloud-user-3", email: "cloud3@example.com", passwordHash: "h", nickname: "用户3" });
    const token = context.authService.issueToken(user);
    // 直接塞一条占满配额的视频记录(不写真实文件,只占用量)
    context.database.createVideo({
      userId: user.id, title: "占满", courtName: "x", durationSeconds: 1,
      storageFilename: "big.mp4", mimeType: "video/mp4", sizeBytes: QUOTA
    });

    const res = await request(context.app)
      .post("/storage/images")
      .set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "image/png")
      .send(Buffer.from("one-more-byte-image"))
      .expect(413);
    assert.equal(res.body.error.code, "STORAGE_QUOTA_EXCEEDED");
  });

  it("不能看别人的文件(owner-only)", async () => {
    const context = ctx();
    const a = context.database.createUser({ id: "owner-a", email: "a@example.com", passwordHash: "h", nickname: "A" });
    const b = context.database.createUser({ id: "owner-b", email: "b@example.com", passwordHash: "h", nickname: "B" });
    const tokenA = context.authService.issueToken(a);
    const tokenB = context.authService.issueToken(b);
    const up = await request(context.app)
      .post("/storage/images").set("Authorization", `Bearer ${tokenA}`)
      .set("Content-Type", "image/png").send(Buffer.from("a-private-image")).expect(201);
    const id = up.body.data.id as string;
    await request(context.app).get(`/storage/images/${id}`).set("Authorization", `Bearer ${tokenB}`).expect(404);
    await request(context.app).delete(`/storage/files/${id}`).set("Authorization", `Bearer ${tokenB}`).expect(404);
  });
});
