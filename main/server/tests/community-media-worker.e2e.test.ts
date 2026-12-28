import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { afterEach, describe, it } from "node:test";
import request from "supertest";
import { createApp } from "../src/app.js";
import { AuthService } from "../src/auth/auth.service.js";
import { KwilsDatabase } from "../src/db/database.js";
import { LocalMediaWorker } from "../src/media/local-media-worker.js";
import { AliyunOSS } from "../src/storage/aliyun-oss.storage.js";
import { LocalVideoStorage } from "../src/storage/local-video.storage.js";

const temporaryDirectories: string[] = [];
const ffmpegPath = process.env.FFMPEG_PATH?.trim() || "ffmpeg";
const ffprobePath = process.env.FFPROBE_PATH?.trim() || "ffprobe";

afterEach(() => {
  for (const directory of temporaryDirectories.splice(0)) {
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

describe("community media worker", () => {
  it("publishes playable renditions and preserves the original when the post is deleted", async () => {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-community-worker-"));
    temporaryDirectories.push(directory);
    const database = new KwilsDatabase(path.join(directory, "kwils.sqlite"));
    const storage = new LocalVideoStorage(directory);
    const authService = new AuthService("test-secret", 3600);
    const oss = new AliyunOSS();
    const user = database.createUser({
      id: "community-worker-user",
      email: "community-worker@example.com",
      passwordHash: "test-hash",
      nickname: "转码测试用户"
    });
    const token = authService.issueToken(user);

    const sourcePath = path.join(directory, "source.mp4");
    execFileSync(ffmpegPath, [
      "-hide_banner", "-loglevel", "error", "-y",
      "-f", "lavfi", "-i", "testsrc2=size=960x540:rate=30",
      "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
      "-t", "3", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", sourcePath
    ]);
    const stored = storage.adoptFile(sourcePath, "video/mp4");
    const video = database.createVideo({
      userId: user.id,
      title: "真实转码闭环",
      courtName: "测试场地",
      durationSeconds: 3,
      storageFilename: stored.filename,
      mimeType: stored.mimeType,
      sizeBytes: stored.sizeBytes
    });
    database.enqueueMediaPipeline({ userId: user.id, videoId: video.id });

    assert.throws(() => database.createPost({
      userId: user.id,
      title: "不应提前公开",
      content: "媒体仍在处理",
      category: "highlight",
      videoId: video.id,
      mediaVariant: "community_playback"
    }), /COMMUNITY_MEDIA_NOT_READY/);

    const worker = new LocalMediaWorker(database, storage, oss, {
      ffmpegPath,
      ffprobePath,
      pollMilliseconds: 10
    });
    assert.equal(await worker.processNext(), true);
    assert.equal(await worker.processNext(), false);

    const files = database.communityRenditionFiles(video.id);
    assert.equal(files.hlsManifestPath, "master.m3u8");
    assert.equal(files.proxyPath, "proxy.mp4");
    const renditionDirectory = storage.renditionVideoDirectory(video.id);
    assert.equal(fs.existsSync(path.join(renditionDirectory, "master.m3u8")), true);
    assert.equal(fs.existsSync(path.join(renditionDirectory, "720p", "index.m3u8")), true);
    assert.equal(fs.existsSync(path.join(renditionDirectory, "proxy.mp4")), true);
    assert.equal(fs.existsSync(path.join(renditionDirectory, "thumbnail.jpg")), true);
    assert.equal(fs.existsSync(path.join(renditionDirectory, "poster.jpg")), true);

    const proxyProbe = JSON.parse(execFileSync(ffprobePath, [
      "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
      "-of", "json", path.join(renditionDirectory, "proxy.mp4")
    ], { encoding: "utf8" })) as { streams: Array<{ width: number; height: number }> };
    assert.deepEqual(proxyProbe.streams[0], { width: 960, height: 540 });

    const app = createApp({
      database,
      authService,
      videoStorage: storage,
      oss,
      mediaWorker: worker,
      newsService: { async list() { return []; } }
    });
    const created = await request(app)
      .post("/posts")
      .set("Authorization", `Bearer ${token}`)
      .send({
        title: "真实 HLS 高光",
        content: "从原录像生成社区播放资产。",
        category: "highlight",
        videoId: video.id,
        mediaVariant: "community_playback",
        topics: ["闭环"]
      })
      .expect(201);
    const postId = created.body.data.id as string;
    assert.equal(created.body.data.hlsPlaybackPath, `/videos/${video.id}/hls/master.m3u8`);
    assert.equal(created.body.data.proxyPlaybackPath, `/videos/${video.id}/file/public`);

    const master = await request(app).get(`/videos/${video.id}/hls/master.m3u8`).expect(200);
    assert.match(master.text, /720p\/index\.m3u8/);
    const mediaPlaylist = await request(app).get(`/videos/${video.id}/hls/720p/index.m3u8`).expect(200);
    const segment = mediaPlaylist.text.split("\n").find((line: string) => line.endsWith(".ts"));
    assert.ok(segment);
    await request(app).get(`/videos/${video.id}/hls/720p/${segment}`).expect(200);
    await request(app).get(`/videos/${video.id}/file/public`).expect(200).expect("Content-Type", /video\/mp4/);

    await request(app).post(`/posts/${postId}/like`).set("Authorization", `Bearer ${token}`).expect(200);
    await request(app)
      .post(`/posts/${postId}/comment`)
      .set("Authorization", `Bearer ${token}`)
      .send({ content: "闭环评论" })
      .expect(201);
    const detail = await request(app).get(`/posts/${postId}`).set("Authorization", `Bearer ${token}`).expect(200);
    assert.equal(detail.body.data.post.likes, 1);
    assert.equal(detail.body.data.comments.length, 1);

    const originalPath = storage.uploadedPath(stored.filename);
    assert.equal(fs.existsSync(originalPath), true);
    const deleted = await request(app)
      .delete(`/posts/${postId}`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(deleted.body.data.originalRecordingPreserved, true);
    assert.equal(deleted.body.data.renditionReleased, true);
    assert.equal(fs.existsSync(originalPath), true);
    assert.equal(fs.existsSync(renditionDirectory), false);
    await request(app).get(`/videos/${video.id}/hls/master.m3u8`).expect(404);
  });
});
