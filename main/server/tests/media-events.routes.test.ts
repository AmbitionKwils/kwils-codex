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
import { MediaEventBus, formatSSE, makeEvent, type SSEWriter } from "../src/media/media-events.js";

const temporaryDirectories: string[] = [];
afterEach(() => {
  for (const directory of temporaryDirectories.splice(0)) {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

function ctx() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-events-test-"));
  temporaryDirectories.push(directory);
  const database = new KwilsDatabase(":memory:");
  const authService = new AuthService("test-secret", 3600);
  const storage = new LocalVideoStorage(directory);
  const app = createApp({
    database, authService, videoStorage: storage,
    newsService: { async list() { return []; } },
  });
  const bus = app.locals.mediaEventBus as MediaEventBus;
  return { app, database, authService, bus };
}

function collector(): { frames: string[] } & SSEWriter {
  const frames: string[] = [];
  return { frames, write(chunk: string) { frames.push(chunk); } };
}

describe("媒体事件总线 MediaEventBus", () => {
  it("publish 广播 SSE 帧给订阅者;取消订阅后不再收到", () => {
    const bus = new MediaEventBus();
    const c = collector();
    const unsub = bus.subscribe(c);
    assert.equal(bus.clientCount, 1);

    bus.publish("media_ai_job.updated", { id: "j1", state: "queued" });
    assert.equal(c.frames.length, 1);
    assert.match(c.frames[0], /^event: media_ai_job\.updated\n/);
    const payload = JSON.parse(c.frames[0].split("data: ")[1].trim());
    assert.equal(payload.type, "media_ai_job.updated");
    assert.equal(payload.data.id, "j1");
    assert.ok(payload.at);

    unsub();
    assert.equal(bus.clientCount, 0);
    bus.publish("media_asset.updated", {});
    assert.equal(c.frames.length, 1); // 不再增加
  });

  it("formatSSE / makeEvent 产出标准 heartbeat 帧", () => {
    const frame = formatSSE(makeEvent("heartbeat"));
    assert.match(frame, /^event: heartbeat\ndata: \{.*\}\n\n$/s);
  });

  it("某个订阅者写入抛错不影响其它订阅者,且被自动移除", () => {
    const bus = new MediaEventBus();
    const good = collector();
    const bad: SSEWriter = { write() { throw new Error("client gone"); } };
    bus.subscribe(good);
    bus.subscribe(bad);
    bus.publish("heartbeat", {});
    assert.equal(good.frames.length, 1);
    assert.equal(bus.clientCount, 1); // bad 被移除
  });

  it("带过滤器的用户订阅只收到自己的事件", () => {
    const bus = new MediaEventBus();
    const userA = collector();
    const userB = collector();
    bus.subscribe(userA, (event) => event.type === "heartbeat" || (event.data as { userId?: string }).userId === "u1");
    bus.subscribe(userB, (event) => event.type === "heartbeat" || (event.data as { userId?: string }).userId === "u2");

    bus.publish("media_ai_job.updated", { userId: "u1", id: "j1" });
    bus.publish("heartbeat", {});

    assert.equal(userA.frames.length, 2);
    assert.equal(userB.frames.length, 1);
    assert.ok(userA.frames[0].includes("\"id\":\"j1\""));
    assert.ok(userB.frames[0].startsWith("event: heartbeat"));
  });
});

describe("后台 SSE 事件流 GET /admin/media/events + 触发", () => {
  it("App 用户事件流未登录时返回 401", async () => {
    const c = ctx();
    await request(c.app).get("/media/events").expect(401);
  });

  it("配置 token 后,缺失/错误 token 401(不进入流)", async () => {
    const c = ctx();
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      await request(c.app).get("/admin/media/events").expect(401);
      await request(c.app).get("/admin/media/events").set("x-admin-token", "wrong").expect(401);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });

  it("后台 retry/cancel 会向事件总线发 media_ai_job.updated", async () => {
    const c = ctx();
    const u = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    c.database.syncMedia(u.id, {
      aiJobs: [
        { id: "failed-1", type: "highlight_cloud", state: "failed", error: "超时", retryCount: 0 },
        { id: "proc-1", type: "rally_segment", state: "processing", progress: 0.5 },
      ],
    });
    const sub = collector();
    const unsub = c.bus.subscribe(sub);

    await request(c.app).patch("/admin/media/ai-jobs/failed-1").send({ action: "retry" }).expect(200);
    await request(c.app).patch("/admin/media/ai-jobs/proc-1").send({ action: "cancel" }).expect(200);
    unsub();

    const events = sub.frames
      .filter((f) => f.startsWith("event: media_ai_job.updated"))
      .map((f) => JSON.parse(f.split("data: ")[1].trim()));
    assert.ok(events.some((e) => e.data.id === "failed-1" && e.data.action === "retry" && e.data.state === "queued"));
    assert.ok(events.some((e) => e.data.id === "proc-1" && e.data.action === "cancel" && e.data.state === "cancelled"));
  });

  it("App /media/sync 写库后发 media_asset.updated / media_ai_job.updated", async () => {
    const c = ctx();
    const u = c.database.createUser({ id: "u1", email: "u1@example.com", passwordHash: "h", nickname: "球友" });
    const token = c.authService.issueToken(u);
    const sub = collector();
    const unsub = c.bus.subscribe(sub);

    await request(c.app).post("/media/sync").set("Authorization", `Bearer ${token}`).send({
      assets: [{ id: "a1", title: "训练回放" }],
      aiJobs: [{ id: "j1", type: "highlight_local", state: "queued" }],
    }).expect(200);
    unsub();

    assert.ok(sub.frames.some((f) => f.startsWith("event: media_asset.updated")));
    assert.ok(sub.frames.some((f) => f.startsWith("event: media_ai_job.updated")));
  });
});
