import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { DatabaseSync } from "node:sqlite";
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

describe("product routes", () => {
  it("registers, authenticates, uploads, posts, likes, favorites and comments", async () => {
    const context = testContext();
    const app = context.app;
    const registration = await request(app)
      .post("/auth/register")
      .send({ accountNumber: "10000001", password: "password123", nickname: "测试球友" })
      .expect(201);
    const token = registration.body.data.token as string;
    const tokenPayload = JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString("utf8")) as Record<string, unknown>;
    assert.deepEqual(Object.keys(tokenPayload).sort(), ["exp", "id"]);
    assert.equal(registration.body.data.profile.nickname, "测试球友");

    const partnerRegistration = await request(app)
      .post("/auth/register")
      .send({ accountNumber: "10000002", password: "password123", nickname: "搭档球友" })
      .expect(201);
    const partnerToken = partnerRegistration.body.data.token as string;
    const partnerUserId = partnerRegistration.body.data.profile.id as string;

    await request(app)
      .post("/auth/login")
      .send({ accountNumber: "10000001", password: "incorrect" })
      .expect(401);

    await request(app).get("/user/profile").expect(401);
    await request(app)
      .get("/user/profile")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);

    const upload = await request(app)
      .post("/videos/upload")
      .set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "video/quicktime")
      .set("x-video-title", encodeURIComponent("周末双打"))
      .set("x-court-name", encodeURIComponent("3号场"))
      .set("x-video-duration", "12.5")
      .send(Buffer.from("local-video"))
      .expect(201);
    assert.equal(upload.body.data.title, "周末双打");
    assert.equal(upload.body.data.hasCover, false);
    assert.equal(upload.body.data.coverPath, null);
    const userId = registration.body.data.profile.id as string;
    assert.equal(context.database.completeCommunityRendition(
      userId,
      upload.body.data.id,
      "test-worker-v1",
      { hlsManifestPath: "master.m3u8", proxyPath: "proxy.mp4" }
    ), true);

    await request(app)
      .get(`/videos/${upload.body.data.id}/cover`)
      .expect(404);

    const videos = await request(app)
      .get("/videos")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(videos.body.data.length, 1);

    const created = await request(app)
      .post("/posts")
      .set("Authorization", `Bearer ${token}`)
      .send({
        title: "今天接杀更稳了",
        content: "本地录像回看后，准备继续练第三拍。",
        category: "比赛复盘",
        videoId: upload.body.data.id,
        mediaVariant: "community_playback",
        topics: ["接杀", "双打"]
      })
      .expect(201);
    const postId = created.body.data.id as string;
    assert.equal(created.body.data.videoId, upload.body.data.id);
    assert.equal(created.body.data.hasVideoCover, false);
    assert.equal(created.body.data.videoCoverPath, null);
    assert.equal(created.body.data.moderationState, "visible");

    const liked = await request(app)
      .post(`/posts/${postId}/like`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(liked.body.data.likes, 1);
    assert.equal(liked.body.data.liked, true);

    const favorited = await request(app)
      .post(`/posts/${postId}/favorite`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(favorited.body.data.favorites, 1);
    assert.equal(favorited.body.data.favorited, true);

    const realtimeFrames: string[] = [];
    const unsubscribeRealtime = app.locals.mediaEventBus.subscribe({
      write(frame: string) { realtimeFrames.push(frame); }
    });
    const commented = await request(app)
      .post(`/posts/${postId}/comment`)
      .set("Authorization", `Bearer ${token}`)
      .send({ content: "下一场继续录。" })
      .expect(201);
    unsubscribeRealtime();
    assert.equal(commented.body.data.comments.length, 1);
    assert.equal(commented.body.data.comments[0].content, "下一场继续录。");
    assert.equal(realtimeFrames.length, 1);
    assert.match(realtimeFrames[0]!, /community\.post_stats\.updated/);
    assert.match(realtimeFrames[0]!, /"commentCount":1/);

    const feed = await request(app)
      .get("/community/feed?offset=0&limit=12")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(feed.body.data.items[0].id, postId);
    assert.equal(feed.body.data.items[0].comments, 1);
    assert.equal(feed.body.data.items[0].favorites, 1);
    assert.equal(feed.body.data.items[0].favorited, true);
    assert.equal(feed.body.data.items[0].videoId, upload.body.data.id);
    assert.equal(feed.body.data.items[0].aiOrganized, false);
    assert.equal(typeof feed.body.data.items[0].hotScore, "number");
    assert.match(feed.body.data.items[0].feedReason, /近期发布|社区新内容/);
    assert.equal(feed.body.data.items[0].mediaVariant, "community_playback");
    assert.equal(feed.body.data.items[0].topics.length, 2);
    assert.equal(feed.body.data.hasMore, false);
    assert.equal(feed.body.data.nextCursor, null);
    const newsCard = feed.body.data.items.find((item: { externalStory?: boolean }) => item.externalStory === true);
    assert.ok(newsCard);
    assert.match(newsCard.id, /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i);
    assert.equal(newsCard.sourceName, "Badminton Asia");
    assert.equal(newsCard.externalSourceURL, "https://badmintonasia.org/");
    assert.equal(newsCard.aiOrganized, true);
    assert.equal(newsCard.feedReason, "实时体育热点");
    assert.equal(newsCard.likes, 0);
    assert.equal(newsCard.comments, 0);
    assert.equal(newsCard.favorites, 0);

    const unfavorited = await request(app)
      .post(`/posts/${postId}/favorite`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(unfavorited.body.data.favorites, 0);
    assert.equal(unfavorited.body.data.favorited, false);

    const creatorAnalytics = await request(app)
      .get(`/posts/${postId}/creator-analytics`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(creatorAnalytics.body.data.likes, 1);
    assert.equal(creatorAnalytics.body.data.comments, 1);
    assert.equal(creatorAnalytics.body.data.collections, 0);
    assert.equal(creatorAnalytics.body.data.completionRate, null);

    const partnerPost = await request(app)
      .post("/posts")
      .set("Authorization", `Bearer ${partnerToken}`)
      .send({
        title: "搭档今天练了网前",
        content: "封网更主动了。",
        category: "技术交流"
      })
      .expect(201);
    const partnerPostId = partnerPost.body.data.id as string;

    const users = await request(app)
      .get("/community/users")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(users.body.data[0].nickname, "搭档球友");
    assert.equal(users.body.data[0].isFollowing, false);

    const followed = await request(app)
      .post(`/community/users/${partnerUserId}/follow`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(followed.body.data.isFollowing, true);

    const followingFeed = await request(app)
      .get("/community/following/feed?offset=0&limit=12")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(followingFeed.body.data.items[0].id, partnerPostId);
    assert.equal(followingFeed.body.data.items[0].followingAuthor, true);
    assert.equal(followingFeed.body.data.hasMore, false);

    const unfollowed = await request(app)
      .post(`/community/users/${partnerUserId}/follow`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(unfollowed.body.data.isFollowing, false);

    const emptyFollowingFeed = await request(app)
      .get("/community/following/feed?offset=0&limit=12")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(emptyFollowingFeed.body.data.items.length, 0);

    await request(app).get("/community/news").expect(401);
    const news = await request(app)
      .get("/community/news")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(news.body.data.length, 1);
    assert.equal(news.body.data[0].source, "Badminton Asia");
    assert.equal(news.body.data[0].localizedTitle, "官方 badminton 资讯");

    const deleted = await request(app)
      .delete(`/posts/${postId}`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(deleted.body.data.originalRecordingPreserved, true);
    assert.equal(deleted.body.data.renditionReleased, true);
    const videosAfterDelete = await request(app)
      .get("/videos")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(videosAfterDelete.body.data.some((video: { id: string }) => video.id === upload.body.data.id), true);
  });

  it("uploads ordered image assets before publishing and enforces image privacy and ownership", async () => {
    const context = testContext();
    const owner = await request(context.app)
      .post("/auth/register")
      .send({ accountNumber: "10000021", password: "password123", nickname: "图片作者" })
      .expect(201);
    const ownerToken = owner.body.data.token as string;
    const other = await request(context.app)
      .post("/auth/register")
      .send({ accountNumber: "10000022", password: "password123", nickname: "其他用户" })
      .expect(201);
    const otherToken = other.body.data.token as string;

    const first = await request(context.app)
      .post("/storage/images")
      .set("Authorization", `Bearer ${ownerToken}`)
      .set("Content-Type", "image/jpeg")
      .set("x-file-title", encodeURIComponent("第一张"))
      .send(Buffer.from("first-image"))
      .expect(201);
    const second = await request(context.app)
      .post("/storage/images")
      .set("Authorization", `Bearer ${ownerToken}`)
      .set("Content-Type", "image/jpeg")
      .set("x-file-title", encodeURIComponent("第二张"))
      .send(Buffer.from("second-image"))
      .expect(201);

    await request(context.app)
      .post("/posts")
      .set("Authorization", `Bearer ${otherToken}`)
      .send({
        title: "不能引用别人的图片",
        content: "所有权校验",
        category: "images",
        media: [{ mediaAssetId: first.body.data.id, sortOrder: 0, aspectRatio: 1 }]
      })
      .expect(409);

    const created = await request(context.app)
      .post("/posts")
      .set("Authorization", `Bearer ${ownerToken}`)
      .send({
        title: "双打动作拆解",
        content: "两张连续动作图。",
        category: "images",
        visibility: "public",
        media: [
          { mediaAssetId: second.body.data.id, sortOrder: 1, aspectRatio: 0.75 },
          { mediaAssetId: first.body.data.id, sortOrder: 0, aspectRatio: 1.5 }
        ]
      })
      .expect(201);
    assert.equal(created.body.data.contentTypeRaw, "images");
    assert.deepEqual(created.body.data.media.map((item: { mediaAssetId: string }) => item.mediaAssetId), [
      first.body.data.id,
      second.body.data.id
    ]);
    assert.deepEqual(created.body.data.media.map((item: { aspectRatio: number }) => item.aspectRatio), [1.5, 0.75]);

    await request(context.app).get(`/storage/images/${first.body.data.id}/public`).expect(200);
    await request(context.app)
      .delete(`/storage/files/${first.body.data.id}`)
      .set("Authorization", `Bearer ${ownerToken}`)
      .expect(409);

    const privateImage = await request(context.app)
      .post("/storage/images")
      .set("Authorization", `Bearer ${ownerToken}`)
      .set("Content-Type", "image/jpeg")
      .send(Buffer.from("private-image"))
      .expect(201);
    const privatePost = await request(context.app)
      .post("/posts")
      .set("Authorization", `Bearer ${ownerToken}`)
      .send({
        title: "私人动作图",
        content: "仅自己可见。",
        category: "images",
        visibility: "private",
        media: [{ mediaAssetId: privateImage.body.data.id, sortOrder: 0, aspectRatio: 1 }]
      })
      .expect(201);
    assert.equal(privatePost.body.data.media[0].thumbnailPath, `/storage/images/${privateImage.body.data.id}`);
    await request(context.app).get(`/storage/images/${privateImage.body.data.id}/public`).expect(404);
    await request(context.app)
      .get(`/storage/images/${privateImage.body.data.id}`)
      .set("Authorization", `Bearer ${ownerToken}`)
      .expect(200);

    await request(context.app)
      .delete(`/posts/${created.body.data.id}`)
      .set("Authorization", `Bearer ${ownerToken}`)
      .expect(200);
    await request(context.app)
      .delete(`/storage/files/${first.body.data.id}`)
      .set("Authorization", `Bearer ${ownerToken}`)
      .expect(200);
  });

  it("requires a unique eight-digit account number", async () => {
    const app = testApp();
    await request(app)
      .post("/auth/register")
      .send({ accountNumber: "1234567", password: "password123", nickname: "短账号" })
      .expect(400);
    await request(app)
      .post("/auth/register")
      .send({ accountNumber: "1234567a", password: "password123", nickname: "非数字账号" })
      .expect(400);
    await request(app)
      .post("/auth/register")
      .send({ accountNumber: "10000003", password: "password123", nickname: "首个账号" })
      .expect(201);
    const duplicate = await request(app)
      .post("/auth/register")
      .send({ accountNumber: "10000003", password: "password456", nickname: "重复账号" })
      .expect(409);
    assert.equal(duplicate.body.error.code, "ACCOUNT_ALREADY_REGISTERED");
  });

  it("rate limits repeated failed authentication attempts", async () => {
    const app = testApp();
    for (let attempt = 0; attempt < 20; attempt += 1) {
      await request(app)
        .post("/auth/login")
        .send({ accountNumber: "invalid", password: "password123" })
        .expect(400);
    }
    const limited = await request(app)
      .post("/auth/login")
      .send({ accountNumber: "invalid", password: "password123" })
      .expect(429);
    assert.equal(limited.body.error.code, "AUTH_RATE_LIMITED");
  });

  it("migrates legacy email users without fabricating account numbers", () => {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-account-migration-"));
    temporaryDirectories.push(directory);
    const databasePath = path.join(directory, "legacy.sqlite");
    const legacy = new DatabaseSync(databasePath);
    legacy.exec(`
      CREATE TABLE users (
        id TEXT PRIMARY KEY,
        email TEXT NOT NULL UNIQUE COLLATE NOCASE,
        password_hash TEXT NOT NULL,
        nickname TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        created_at TEXT NOT NULL
      ) STRICT;
      INSERT INTO users (id, email, password_hash, nickname, status, created_at)
      VALUES ('legacy-user', 'legacy@example.com', 'legacy-hash', '旧用户', 'active', '2026-01-01T00:00:00.000Z');
      CREATE TABLE registration_verification_codes (
        email TEXT PRIMARY KEY,
        code_hash TEXT NOT NULL,
        expires_at TEXT NOT NULL,
        resend_after TEXT NOT NULL,
        attempt_count INTEGER NOT NULL DEFAULT 0
      ) STRICT;
    `);
    legacy.close();

    const migrated = new KwilsDatabase(databasePath);
    const legacyUser = migrated.findUserById("legacy-user");
    assert.equal(legacyUser?.account_number, null);
    assert.equal(legacyUser?.email, "legacy@example.com");

    const accountUser = migrated.createUser({
      id: "account-user",
      accountNumber: "10000005",
      passwordHash: "account-hash",
      nickname: "数字用户"
    });
    assert.equal(accountUser.account_number, "10000005");
    assert.equal(accountUser.email, null);

    const inspection = new DatabaseSync(databasePath);
    const verificationTable = inspection.prepare(`
      SELECT name FROM sqlite_master
      WHERE type = 'table' AND name = 'registration_verification_codes'
    `).get();
    inspection.close();
    assert.equal(verificationTable, undefined);
  });

  it("reuses the owner's selected AI highlight cover when uploading a highlight clip for community publishing", async () => {
    const context = testContext();
    const user = context.database.createUser({
      id: "highlight-publisher",
      email: "highlight-publisher@example.com",
      passwordHash: "test-hash",
      nickname: "高光发布者"
    });
    const token = context.authService.issueToken(user);
    const sourceVideo = context.database.createVideo({
      userId: user.id,
      title: "AI source",
      courtName: "1号场",
      durationSeconds: 15,
      storageFilename: "source-highlight.mp4",
      mimeType: "video/mp4",
      sizeBytes: 1024
    });
    const job = context.database.createAIJob({
      userId: user.id,
      videoId: sourceVideo.id,
      kind: "auto_edit",
      status: "completed",
      input: { videoId: sourceVideo.id, targetDurationSeconds: 15 }
    });
    const selectedCoverBytes = Buffer.from("selected-ai-highlight-cover");
    const selectedCoverFilename = "selected-highlight-cover.jpg";
    fs.writeFileSync(context.storage.aiExportPath(selectedCoverFilename), selectedCoverBytes);
    const clip = context.database.createHighlightClip({
      videoId: sourceVideo.id,
      jobId: job.id,
      title: "AI 15 秒高光",
      durationSeconds: 15,
      storageFilename: "selected-highlight.mp4",
      coverFilename: selectedCoverFilename,
      status: "exported"
    });

    const upload = await request(context.app)
      .post("/videos/upload")
      .set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "video/mp4")
      .set("x-video-title", encodeURIComponent("AI 15 秒高光"))
      .set("x-court-name", encodeURIComponent("1号场"))
      .set("x-video-duration", "15")
      .set("x-highlight-clip-id", clip.id)
      .send(Buffer.from("uploaded-highlight-video"))
      .expect(201);

    assert.equal(upload.body.data.hasCover, true);
    assert.equal(upload.body.data.coverPath, `/videos/${upload.body.data.id}/cover`);

    const publishedCover = await request(context.app)
      .get(`/videos/${upload.body.data.id}/cover`)
      .expect(200);
    assert.deepEqual(publishedCover.body, selectedCoverBytes);
  });

  it("does not reuse another user's AI highlight cover for x-highlight-clip-id from a different owner", async () => {
    const context = testContext();
    // Owner has an exported clip with a real cover file on disk.
    const owner = seedExportedHighlightClip(context, {
      userId: "cover-owner",
      email: "cover-owner@example.com",
      nickname: "封面拥有者",
      writeCover: true
    });
    // A different authenticated user uploads, pointing at the owner's clip id.
    const snooper = context.database.createUser({
      id: "cover-snooper",
      email: "cover-snooper@example.com",
      passwordHash: "test-hash",
      nickname: "蹭封面者"
    });
    const snooperToken = context.authService.issueToken(snooper);

    const upload = await request(context.app)
      .post("/videos/upload")
      .set("Authorization", `Bearer ${snooperToken}`)
      .set("Content-Type", "video/mp4")
      .set("x-video-duration", "15")
      .set("x-highlight-clip-id", owner.clipId)
      .send(Buffer.from("snooper-uploaded-video"))
      .expect(201);

    // No leak: the snooper never receives the owner's cover. With a non-decodable upload
    // body the safe fallback yields no cover, never the other user's image.
    assert.equal(upload.body.data.hasCover, false);
    assert.equal(upload.body.data.coverPath, null);
    await request(context.app)
      .get(`/videos/${upload.body.data.id}/cover`)
      .expect(404);

    // The owner's selected cover file stays untouched on disk.
    assert.equal(fs.existsSync(context.storage.aiExportPath(owner.coverFilename)), true);
  });

  it("falls back to normal cover behavior when x-highlight-clip-id is unknown", async () => {
    const context = testContext();
    const user = context.database.createUser({
      id: "unknown-clip-uploader",
      email: "unknown-clip@example.com",
      passwordHash: "test-hash",
      nickname: "未知clip上传者"
    });
    const token = context.authService.issueToken(user);

    const upload = await request(context.app)
      .post("/videos/upload")
      .set("Authorization", `Bearer ${token}`)
      .set("Content-Type", "video/mp4")
      .set("x-video-duration", "15")
      .set("x-highlight-clip-id", randomUUID())
      .send(Buffer.from("uploaded-video"))
      .expect(201);

    assert.equal(upload.body.data.hasCover, false);
    assert.equal(upload.body.data.coverPath, null);
    await request(context.app)
      .get(`/videos/${upload.body.data.id}/cover`)
      .expect(404);
  });

  it("falls back safely when the owner's exported clip cover file is missing on disk", async () => {
    const context = testContext();
    // Owner clip references a cover_filename, but the file was never written to disk.
    const owner = seedExportedHighlightClip(context, {
      userId: "missing-cover-owner",
      email: "missing-cover@example.com",
      nickname: "封面缺失",
      writeCover: false
    });
    assert.equal(fs.existsSync(context.storage.aiExportPath(owner.coverFilename)), false);

    const upload = await request(context.app)
      .post("/videos/upload")
      .set("Authorization", `Bearer ${owner.token}`)
      .set("Content-Type", "video/mp4")
      .set("x-video-duration", "15")
      .set("x-highlight-clip-id", owner.clipId)
      .send(Buffer.from("uploaded-video"))
      .expect(201);

    // No crash, stable no-cover fallback.
    assert.equal(upload.body.data.hasCover, false);
    assert.equal(upload.body.data.coverPath, null);
    await request(context.app)
      .get(`/videos/${upload.body.data.id}/cover`)
      .expect(404);
  });

  it("supports cursor ranking, server search, topic relations, privacy-gated events and moderation", async () => {
    const context = testContext();
    const user = context.database.createUser({
      id: randomUUID(), email: "community-v3@example.com", passwordHash: "test-hash", nickname: "社区三期"
    });
    const token = context.authService.issueToken(user);
    const postIds: string[] = [];
    for (let index = 0; index < 5; index += 1) {
      const response = await request(context.app)
        .post("/posts")
        .set("Authorization", `Bearer ${token}`)
        .send({
          title: `训练闭环 ${index}`,
          content: "真实训练记录",
          category: "training",
          location: index % 2 === 0 ? "青岛羽羽中心" : "上海训练馆",
          topics: ["步法训练", index % 2 === 0 ? "双打" : "单打"]
        })
        .expect(201);
      postIds.push(response.body.data.id as string);
    }
    const privatePost = await request(context.app)
      .post("/posts")
      .set("Authorization", `Bearer ${token}`)
      .send({
        title: "训练闭环 私密",
        content: "不能进入任何公开信息流。",
        category: "training",
        location: "青岛羽羽中心",
        visibility: "private",
        topics: ["步法训练"]
      })
      .expect(201);

    const first = await request(context.app)
      .get("/community/feed?limit=2")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(first.body.data.items.length, 2);
    assert.equal(typeof first.body.data.nextCursor, "string");
    assert.equal(typeof first.body.data.items[0].rankScore, "number");
    assert.equal(typeof first.body.data.items[0].rankReason, "string");

    const second = await request(context.app)
      .get(`/community/feed?limit=2&cursor=${encodeURIComponent(first.body.data.nextCursor)}`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    const firstIDs = new Set(first.body.data.items.map((item: { id: string }) => item.id));
    assert.equal(second.body.data.items.some((item: { id: string }) => firstIDs.has(item.id)), false);
    assert.equal(first.body.data.items.some((item: { id: string }) => item.id === privatePost.body.data.id), false);
    assert.equal(second.body.data.items.some((item: { id: string }) => item.id === privatePost.body.data.id), false);

    const nearbyFirst = await request(context.app)
      .get("/community/nearby/feed?city=%E9%9D%92%E5%B2%9B&limit=2")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(nearbyFirst.body.data.items.length, 2);
    assert.equal(nearbyFirst.body.data.items.every((item: { location: string }) => item.location.includes("青岛")), true);
    assert.equal(typeof nearbyFirst.body.data.nextCursor, "string");
    const nearbySecond = await request(context.app)
      .get(`/community/nearby/feed?city=%E9%9D%92%E5%B2%9B&limit=2&cursor=${encodeURIComponent(nearbyFirst.body.data.nextCursor)}`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    const nearbyFirstIDs = new Set(nearbyFirst.body.data.items.map((item: { id: string }) => item.id));
    assert.equal(nearbySecond.body.data.items.some((item: { id: string }) => nearbyFirstIDs.has(item.id)), false);
    assert.equal(nearbySecond.body.data.items.some((item: { id: string }) => item.id === privatePost.body.data.id), false);

    const latestFirst = await request(context.app)
      .get("/community/latest/feed?limit=2")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    const latestSecond = await request(context.app)
      .get(`/community/latest/feed?limit=2&cursor=${encodeURIComponent(latestFirst.body.data.nextCursor)}`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    const latestFirstIDs = new Set(latestFirst.body.data.items.map((item: { id: string }) => item.id));
    assert.equal(latestSecond.body.data.items.some((item: { id: string }) => latestFirstIDs.has(item.id)), false);
    assert.equal([...latestFirst.body.data.items, ...latestSecond.body.data.items]
      .some((item: { id: string }) => item.id === privatePost.body.data.id), false);

    const search = await request(context.app)
      .get("/community/search?query=%E8%AE%AD%E7%BB%83%E9%97%AD%E7%8E%AF")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(search.body.data.posts.length, 5);
    assert.equal(search.body.data.posts.some((item: { id: string }) => item.id === privatePost.body.data.id), false);
    assert.ok(search.body.data.topics.some((topic: { displayName: string }) => topic.displayName === "步法训练"));

    const otherUser = context.database.createUser({
      id: randomUUID(), email: "community-v3-reader@example.com", passwordHash: "test-hash", nickname: "其他球友"
    });
    await request(context.app)
      .get(`/posts/${privatePost.body.data.id}`)
      .set("Authorization", `Bearer ${context.authService.issueToken(otherUser)}`)
      .expect(404);

    const eventId = randomUUID();
    const suppressed = await request(context.app)
      .post("/community/events/batch")
      .set("Authorization", `Bearer ${token}`)
      .send({ events: [{ eventId, postId: postIds[0], type: "postOpen", timestamp: new Date().toISOString(), context: {} }] })
      .expect(200);
    assert.equal(suppressed.body.data.privacySuppressed, true);

    await request(context.app)
      .put("/user/privacy-preferences")
      .set("Authorization", `Bearer ${token}`)
      .send({
        defaultRecordingVisibility: "private", autoCloudUpload: false, allowAnalysis: false,
        allowCommunityReuse: false, locationSharing: false, analyticsConsent: true
      })
      .expect(200);
    const accepted = await request(context.app)
      .post("/community/events/batch")
      .set("Authorization", `Bearer ${token}`)
      .send({ events: [
        { eventId, postId: postIds[0], type: "postOpen", timestamp: new Date().toISOString(), context: {} },
        { eventId, postId: postIds[0], type: "postOpen", timestamp: new Date().toISOString(), context: {} }
      ] })
      .expect(202);
    assert.equal(accepted.body.data.accepted, 1);
    assert.equal(accepted.body.data.duplicates, 1);

    await request(context.app)
      .post(`/posts/${postIds[0]}/report`)
      .set("Authorization", `Bearer ${token}`)
      .send({ reason: "other", detail: "测试审核队列" })
      .expect(201);
    await request(context.app)
      .post(`/posts/${postIds[0]}/hide`)
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    const afterHide = await request(context.app)
      .get("/community/feed?limit=24")
      .set("Authorization", `Bearer ${token}`)
      .expect(200);
    assert.equal(afterHide.body.data.items.some((item: { id: string }) => item.id === postIds[0]), false);
  });
});

function testApp() {
  return testContext().app;
}

function testContext() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-server-test-"));
  temporaryDirectories.push(directory);
  const database = new KwilsDatabase(":memory:");
  const authService = new AuthService("test-secret", 3600);
  const storage = new LocalVideoStorage(directory);
  const app = createApp({
    database,
    authService,
    videoStorage: storage,
    newsService: {
      async list() {
        return [{
          id: "official-news-1",
          title: "Official badminton news",
          source: "Badminton Asia",
          url: "https://badmintonasia.org/",
          publishedAt: "2026-06-02T00:00:00.000Z",
          summary: "Official RSS fixture for route verification.",
          localizedTitle: "官方 badminton 资讯",
          localizedSummary: "官方 RSS fixture for route verification.",
          articleBody: "官方 RSS fixture for route verification.",
          aiOrganized: true
        }];
      }
    }
  });
  return { app, database, authService, storage };
}

function seedExportedHighlightClip(
  context: ReturnType<typeof testContext>,
  options: { userId: string; email: string; nickname: string; writeCover: boolean }
): { clipId: string; coverFilename: string; coverBytes: Buffer; token: string } {
  const user = context.database.createUser({
    id: options.userId,
    email: options.email,
    passwordHash: "test-hash",
    nickname: options.nickname
  });
  const token = context.authService.issueToken(user);
  const sourceVideo = context.database.createVideo({
    userId: user.id,
    title: "AI source",
    courtName: "1号场",
    durationSeconds: 15,
    storageFilename: `source-${randomUUID()}.mp4`,
    mimeType: "video/mp4",
    sizeBytes: 1024
  });
  const job = context.database.createAIJob({
    userId: user.id,
    videoId: sourceVideo.id,
    kind: "auto_edit",
    status: "completed",
    input: { videoId: sourceVideo.id }
  });
  const coverFilename = `selected-${randomUUID()}.jpg`;
  const coverBytes = Buffer.from(`ai-cover-${options.userId}`);
  if (options.writeCover) {
    fs.writeFileSync(context.storage.aiExportPath(coverFilename), coverBytes);
  }
  const clip = context.database.createHighlightClip({
    videoId: sourceVideo.id,
    jobId: job.id,
    title: "AI 高光",
    durationSeconds: 15,
    storageFilename: `clip-${randomUUID()}.mp4`,
    coverFilename,
    status: "exported"
  });
  return { clipId: clip.id, coverFilename, coverBytes, token };
}
