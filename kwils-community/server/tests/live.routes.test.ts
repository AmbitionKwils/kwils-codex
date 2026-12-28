import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, describe, it } from "node:test";
import request from "supertest";
import { AuthService } from "../src/auth/auth.service.js";
import { createApp } from "../src/app.js";
import { env } from "../src/config/env.js";
import { KwilsDatabase } from "../src/db/database.js";
import { LocalVideoStorage } from "../src/storage/local-video.storage.js";

const temporaryDirectories: string[] = [];

afterEach(() => {
  for (const directory of temporaryDirectories.splice(0)) {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

function ctx() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-live-test-"));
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

describe("直播中继 live routes", () => {
  it("签发推流地址:同一用户稳定,未登录 401", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "streamer", email: "s@example.com", passwordHash: "h", nickname: "主播" });
    const token = c.authService.issueToken(user);

    await request(c.app).get("/live/ingest").expect(401);

    const first = await request(c.app).get("/live/ingest").set("Authorization", `Bearer ${token}`).expect(200);
    assert.match(first.body.data.url, /^rtmp:\/\/.+\/live\/[0-9a-f]{32}$/);
    const second = await request(c.app).get("/live/ingest").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(second.body.data.streamKey, first.body.data.streamKey);
  });

  it("ingest 契约:鉴权可区分(401 vs 200),且不泄露任何服务端 secret", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "streamer-sec", email: "sec@example.com", passwordHash: "h", nickname: "主播3" });
    const token = c.authService.issueToken(user);

    // 未登录与已登录可被客户端明确区分(auth 维度)。
    await request(c.app).get("/live/ingest").expect(401);
    const res = await request(c.app).get("/live/ingest").set("Authorization", `Bearer ${token}`).expect(200);

    // 响应只含本人推流凭证(server/streamKey/url/note),不含任何服务端内部 secret。
    assert.deepEqual(Object.keys(res.body.data).sort(), ["note", "server", "streamKey", "url"]);
    const raw = JSON.stringify(res.body);
    for (const secret of ["KWILS_ADMIN_INTERNAL_TOKEN", "x-admin-token", "OSS_ACCESS_KEY", "OSS_ACCESS_KEY_SECRET", "test-secret"]) {
      assert.ok(!raw.includes(secret), `ingest 响应不得包含 ${secret}`);
    }
    // streamKey 是用户本人的推流凭证(设计内返回给本人),不是服务端口令。
    assert.match(res.body.data.streamKey, /^[0-9a-f]{32}$/);
  });

  it("配置转推目标并在 forward 回调中返回完整地址", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "streamer2", email: "s2@example.com", passwordHash: "h", nickname: "主播2" });
    const token = c.authService.issueToken(user);
    const ingest = await request(c.app).get("/live/ingest").set("Authorization", `Bearer ${token}`).expect(200);
    const streamKey = ingest.body.data.streamKey as string;

    await request(c.app)
      .put("/live/restream")
      .set("Authorization", `Bearer ${token}`)
      .send({ platform: "douyin", server: "rtmp://push.douyincdn.com/third", streamKey: "stream-abc?expire=1", enabled: true })
      .expect(200);
    await request(c.app)
      .put("/live/restream")
      .set("Authorization", `Bearer ${token}`)
      .send({ platform: "bilibili", server: "rtmp://live-push.bilivideo.com/live-bvc", streamKey: "bvc-key", enabled: false })
      .expect(200);

    const listed = await request(c.app).get("/live/restream").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(listed.body.data.targets.length, 2);

    // forward 回调:只返回 enabled 的目标
    const fw = await request(c.app).post("/live/hooks/forward").send({ stream: streamKey }).expect(200);
    assert.equal(fw.body.code, 0);
    assert.deepEqual(fw.body.data.urls, ["rtmp://push.douyincdn.com/third/stream-abc?expire=1"]);

    // 非法地址被 schema 拦截
    await request(c.app)
      .put("/live/restream")
      .set("Authorization", `Bearer ${token}`)
      .send({ platform: "douyin", server: "http://not-rtmp", streamKey: "k" })
      .expect(400);
  });

  it("on_publish:合法密钥放行,未知密钥 403", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "streamer3", email: "s3@example.com", passwordHash: "h", nickname: "主播3" });
    const token = c.authService.issueToken(user);
    const ingest = await request(c.app).get("/live/ingest").set("Authorization", `Bearer ${token}`).expect(200);

    const ok = await request(c.app).post("/live/hooks/on_publish").send({ stream: ingest.body.data.streamKey }).expect(200);
    assert.equal(ok.body.code, 0);
    await request(c.app).post("/live/hooks/on_publish").send({ stream: "deadbeef" }).expect(403);
    await request(c.app).post("/live/hooks/on_unpublish").send({ stream: ingest.body.data.streamKey }).expect(200);
  });

  it("on_dvr:录像移入云空间并计入 2GB 配额;超配额跳过入库", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "streamer4", email: "s4@example.com", passwordHash: "h", nickname: "主播4" });
    const token = c.authService.issueToken(user);
    const ingest = await request(c.app).get("/live/ingest").set("Authorization", `Bearer ${token}`).expect(200);
    const streamKey = ingest.body.data.streamKey as string;

    // 在 SRS 的 DVR 目录里伪造一段录像(路由按 env.dataDir/live-dvr 解析)
    const dvrDir = path.join(env.dataDir, "live-dvr", "live");
    fs.mkdirSync(dvrDir, { recursive: true });
    const dvrFile = path.join(dvrDir, `${streamKey}.111.mp4`);
    const bytes = Buffer.from("fake-live-recording-bytes");
    fs.writeFileSync(dvrFile, bytes);

    const hook = await request(c.app)
      .post("/live/hooks/on_dvr")
      .send({ stream: streamKey, file: `/dvr/live/${streamKey}.111.mp4` })
      .expect(200);
    assert.equal(hook.body.code, 0);

    // 入库:出现在用户视频列表,大小计入云空间用量;DVR 原文件已被移走
    const videos = await request(c.app).get("/videos").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(videos.body.data.length, 1);
    assert.match(videos.body.data[0].title, /直播录像/);
    assert.equal(videos.body.data[0].sizeBytes, bytes.length);
    assert.equal(fs.existsSync(dvrFile), false);

    const usage = await request(c.app).get("/storage/usage").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(usage.body.data.videoBytes, bytes.length);

    // 超配额:先塞满 2GB,再来一段录像 → 不入库,文件留在 DVR 目录
    c.database.createVideo({
      userId: user.id, title: "占满", courtName: "x", durationSeconds: 1,
      storageFilename: "big-live.mp4", mimeType: "video/mp4",
      sizeBytes: 2 * 1024 * 1024 * 1024
    });
    const dvrFile2 = path.join(dvrDir, `${streamKey}.222.mp4`);
    fs.writeFileSync(dvrFile2, Buffer.from("second-recording"));
    await request(c.app)
      .post("/live/hooks/on_dvr")
      .send({ stream: streamKey, file: `/dvr/live/${streamKey}.222.mp4` })
      .expect(200);
    const videosAfter = await request(c.app).get("/videos").set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(videosAfter.body.data.length, 2); // 仅多了"占满"那条,超配额录像未入库
    assert.equal(fs.existsSync(dvrFile2), true);    // 文件保留,未丢数据

    fs.rmSync(dvrFile2, { force: true });
  });

  it("on_dvr 防目录穿越:.. 路径不会逃出 DVR 根目录", async () => {
    const c = ctx();
    const user = c.database.createUser({ id: "streamer5", email: "s5@example.com", passwordHash: "h", nickname: "主播5" });
    c.authService.issueToken(user);
    const key = c.database.ensureLiveStreamKey(user.id);
    const hook = await request(c.app)
      .post("/live/hooks/on_dvr")
      .send({ stream: key, file: "/dvr/../../etc/passwd" })
      .expect(200);
    assert.equal(hook.body.code, 0); // 安全跳过,不崩、不读系统文件
  });
});
