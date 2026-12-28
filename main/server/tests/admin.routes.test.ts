import assert from "node:assert/strict";
import http from "node:http";
import { describe, it } from "node:test";
import request from "supertest";
import { AuthService } from "../src/auth/auth.service.js";
import { createApp } from "../src/app.js";
import { KwilsDatabase } from "../src/db/database.js";

function ctx() {
  const database = new KwilsDatabase(":memory:");
  const authService = new AuthService("test-secret", 3600);
  const app = createApp({
    database,
    authService,
    newsService: { async list() { return []; } }
  });
  return { app, database, authService };
}

describe("admin resource routes", { concurrency: false }, () => {
  it("covers every release admin module with backend-readable rows", async () => {
    const context = ctx();
    const slugs = [
      "users", "content", "arena-posts", "reports", "matches", "membership",
      "recordings", "highlights", "storage", "ai-tasks", "datasets", "annotation",
      "training", "models", "venues", "devices", "courts", "content-review",
      "report-handling", "system-settings", "release-check"
    ];

    for (const slug of slugs) {
      const response = await request(context.app)
        .get(`/admin/resources/${slug}`)
        .expect(200);
      assert.ok(Array.isArray(response.body.data.rows), `${slug} should return rows`);
    }
  });

  it("persists generic admin resource actions in SQLite", async () => {
    const context = ctx();

    const before = await request(context.app)
      .get("/admin/resources/release-check")
      .expect(200);
    assert.ok(before.body.data.rows.some((row: { id: string }) => row.id === "rc-payment"));

    const patched = await request(context.app)
      .patch("/admin/resources/release-check/rc-ios")
      .send({ patch: { status: "通过", state: "真机通过" } })
      .expect(200);
    assert.equal(patched.body.data.row.status, "通过");
    assert.equal(patched.body.data.row.state, "真机通过");

    const after = await request(context.app)
      .get("/admin/resources/release-check")
      .expect(200);
    const row = after.body.data.rows.find((item: { id: string }) => item.id === "rc-ios");
    assert.equal(row.status, "通过");
    assert.equal(row.state, "真机通过");
  });

  it("requires the internal admin token when configured", async () => {
    const previousToken = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "test-admin-token";
    try {
      const context = ctx();
      const user = context.database.createUser({
        id: "secure-player",
        email: "secure-player@example.com",
        passwordHash: "h",
        nickname: "安全测试"
      });

      await request(context.app)
        .get("/admin/resources/users")
        .expect(401);

      const users = await request(context.app)
        .get("/admin/resources/users")
        .set("x-admin-token", "test-admin-token")
        .expect(200);
      assert.equal(users.body.data.rows[0].id, user.id);

      const patched = await request(context.app)
        .patch(`/admin/resources/users/${user.id}`)
        .set("x-admin-token", "test-admin-token")
        .send({ patch: { status: "已封禁" } })
        .expect(200);
      assert.equal(patched.body.data.row.status, "已封禁");
    } finally {
      if (previousToken === undefined) {
        delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      } else {
        process.env.KWILS_ADMIN_INTERNAL_TOKEN = previousToken;
      }
    }
  });

  it("updates users through the admin API and blocks banned users from login", async () => {
    const context = ctx();
    const user = context.database.createUser({
      id: "player-1",
      accountNumber: "10000004",
      passwordHash: await context.authService.hashPassword("password123"),
      nickname: "测试球友"
    });

    const users = await request(context.app)
      .get("/admin/resources/users")
      .expect(200);
    assert.equal(users.body.data.rows[0].id, user.id);
    assert.equal(users.body.data.rows[0].status, "正常");

    const banned = await request(context.app)
      .patch(`/admin/resources/users/${user.id}`)
      .send({ patch: { status: "已封禁" } })
      .expect(200);
    assert.equal(banned.body.data.row.status, "已封禁");

    await request(context.app)
      .post("/auth/login")
      .send({ accountNumber: "10000004", password: "password123" })
      .expect(403);

    await request(context.app)
      .patch(`/admin/resources/users/${user.id}`)
      .send({ patch: { status: "正常" } })
      .expect(200);

    await request(context.app)
      .post("/auth/login")
      .send({ accountNumber: "10000004", password: "password123" })
      .expect(200);
  });

  it("updates content through the admin API and removes hidden posts from app feeds", async () => {
    const context = ctx();
    const author = context.database.createUser({
      id: "author-1",
      email: "author@example.com",
      passwordHash: "h",
      nickname: "作者"
    });
    const viewer = context.database.createUser({
      id: "viewer-1",
      email: "viewer@example.com",
      passwordHash: "h",
      nickname: "观众"
    });
    const viewerToken = context.authService.issueToken(viewer);
    const post = context.database.createPost({
      userId: author.id,
      title: "违规广告",
      content: "点击领取免费球拍",
      category: "帖子"
    });

    const before = await request(context.app)
      .get("/community/feed")
      .set("Authorization", `Bearer ${viewerToken}`)
      .expect(200);
    assert.equal(before.body.data.items.some((item: { id: string }) => item.id === post.id), true);

    const content = await request(context.app)
      .get("/admin/resources/content")
      .expect(200);
    assert.equal(content.body.data.rows.some((row: { id: string }) => row.id === post.id), true);

    const hidden = await request(context.app)
      .patch(`/admin/resources/content/${post.id}`)
      .send({ patch: { status: "已隐藏" } })
      .expect(200);
    assert.equal(hidden.body.data.row.status, "已隐藏");

    const after = await request(context.app)
      .get("/community/feed")
      .set("Authorization", `Bearer ${viewerToken}`)
      .expect(200);
    assert.equal(after.body.data.items.some((item: { id: string }) => item.id === post.id), false);

    await request(context.app)
      .get(`/posts/${post.id}`)
      .set("Authorization", `Bearer ${viewerToken}`)
      .expect(404);
  });
});

describe("admin AI provider routes", { concurrency: false }, () => {
  it("lists built-in provider metadata without plaintext API keys", async () => {
    const context = ctx();

    const response = await request(context.app)
      .get("/admin/ai-providers")
      .expect(200);

    const providers = response.body.data.providers as Array<{
      providerId: string;
      providerName: string;
      apiKeyMasked: string;
      apiKeyConfigured: boolean;
    }>;
    assert.ok(providers.length >= 3);
    assert.ok(providers.some((provider) => provider.providerId === "deepseek"));
    assert.equal(providers.some((provider) => "apiKey" in provider), false);
    assert.equal(JSON.stringify(response.body).includes("DEMO_"), false);
    assert.equal(JSON.stringify(response.body).includes("sk-"), false);
  });

  it("creates custom providers without echoing or storing plaintext API keys in API-visible state", async () => {
    const context = ctx();
    const secret = "SECRET_PROVIDER_KEY_1234567890";

    const created = await request(context.app)
      .post("/admin/ai-providers")
      .send({
        providerId: "custom-secure",
        providerName: "Secure Custom API",
        type: "custom",
        baseUrl: "https://llm.example.com/v1",
        apiKey: secret,
        defaultModel: "secure-chat",
        fallbackModel: "secure-chat-backup",
        availableModels: ["secure-chat", "secure-chat-backup"],
        temperature: 0.2,
        maxTokens: 4096,
        supportsToolCalling: true,
        supportsVision: false,
        supportsFileUpload: false,
        supportsJsonMode: true,
        enabled: true,
        isDefault: false
      })
      .expect(201);

    assert.equal(created.body.data.provider.providerId, "custom-secure");
    assert.equal(created.body.data.provider.apiKeyConfigured, true);
    assert.equal(created.body.data.provider.apiKeyMasked, "SECR••••7890");
    assert.equal(JSON.stringify(created.body).includes(secret), false);
    assert.equal(JSON.stringify(created.body).includes("apiKey\""), false);

    const listed = await request(context.app)
      .get("/admin/ai-providers")
      .expect(200);
    assert.equal(JSON.stringify(listed.body).includes(secret), false);
    const custom = listed.body.data.providers.find((provider: { providerId: string }) => provider.providerId === "custom-secure");
    assert.equal(custom.apiKeyMasked, "SECR••••7890");
    assert.equal(custom.apiKeyConfigured, true);

    const audit = await request(context.app)
      .get("/admin/ai-providers/audit")
      .expect(200);
    assert.equal(JSON.stringify(audit.body).includes(secret), false);
    assert.ok(audit.body.data.logs.some((log: { providerId: string; action: string }) =>
      log.providerId === "custom-secure" && log.action === "create"
    ));
  });

  it("updates provider keys as masked metadata and keeps live connection tests honest until KMS exists", async () => {
    const context = ctx();
    const firstSecret = "FIRST_PROVIDER_KEY_123456";
    const nextSecret = "NEXT_PROVIDER_KEY_987654";

    await request(context.app)
      .post("/admin/ai-providers")
      .send({
        providerId: "custom-rotate",
        providerName: "Rotating API",
        type: "custom",
        baseUrl: "https://rotate.example.com/v1",
        apiKey: firstSecret,
        defaultModel: "rotate-chat",
        availableModels: ["rotate-chat"],
        temperature: 0.3,
        maxTokens: 2048,
        supportsToolCalling: true,
        supportsVision: false,
        supportsFileUpload: false,
        supportsJsonMode: true,
        enabled: true
      })
      .expect(201);

    const patched = await request(context.app)
      .patch("/admin/ai-providers/custom-rotate")
      .send({ apiKey: nextSecret, defaultModel: "rotate-chat-v2", enabled: false })
      .expect(200);

    assert.equal(patched.body.data.provider.apiKeyMasked, "NEXT••••7654");
    assert.equal(patched.body.data.provider.defaultModel, "rotate-chat-v2");
    assert.equal(patched.body.data.provider.enabled, false);
    assert.equal(JSON.stringify(patched.body).includes(firstSecret), false);
    assert.equal(JSON.stringify(patched.body).includes(nextSecret), false);

    const test = await request(context.app)
      .post("/admin/ai-providers/test")
      .send({ providerId: "custom-rotate" })
      .expect(200);
    assert.equal(test.body.data.ok, false);
    assert.equal(test.body.data.status, "kms_not_connected");
    assert.equal(JSON.stringify(test.body).includes(nextSecret), false);

    const providers = await request(context.app)
      .get("/admin/ai-providers")
      .expect(200);
    const persisted = providers.body.data.providers.find((provider: { providerId: string }) =>
      provider.providerId === "custom-rotate"
    );
    assert.equal(persisted.lastConnectionTest.status, "kms_not_connected");
    assert.equal(persisted.lastConnectionTest.latencyMs, null);
    assert.equal(persisted.lastConnectionTest.modelCount, 0);
  });

  it("stores provider API keys through local encrypted secret storage when explicitly configured", async () => {
    const previousSecretKey = process.env.KWILS_AI_PROVIDER_SECRET_KEY;
    const localSecretKey = "local-secret-key-for-tests-32-bytes-minimum";
    const providerKey = "LOCAL_PROVIDER_KEY_1234567890";
    const seenAuth: string[] = [];
    const server = http.createServer((req, res) => {
      seenAuth.push(req.headers.authorization ?? "");
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({ data: [{ id: "kwils-test-model" }] }));
    });

    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const address = server.address();
    assert.ok(address && typeof address === "object");

    process.env.KWILS_AI_PROVIDER_SECRET_KEY = localSecretKey;
    try {
      const context = ctx();
      const baseUrl = `http://127.0.0.1:${address.port}/v1`;

      const created = await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "local-encrypted",
          providerName: "Local Encrypted Provider",
          type: "custom",
          baseUrl,
          apiKey: providerKey,
          defaultModel: "kwils-test-model",
          availableModels: ["kwils-test-model"],
          enabled: true
        })
        .expect(201);

      assert.equal(created.body.data.provider.secretStorage, "local_encrypted");
      assert.equal(created.body.data.provider.apiKeyMasked, "LOCA••••7890");
      assert.equal(created.body.data.provider.lastConnectionTest, null);
      assert.equal(JSON.stringify(created.body).includes(providerKey), false);

      const secretRef = context.database.inspectAIProviderSecretRef("local-encrypted");
      assert.match(secretRef, /^local-encrypted:/);
      assert.equal(secretRef.includes(providerKey), false);

      const tested = await request(context.app)
        .post("/admin/ai-providers/test")
        .send({ providerId: "local-encrypted" })
        .expect(200);

      assert.equal(tested.body.data.ok, true);
      assert.equal(tested.body.data.status, "connected");
      assert.deepEqual(tested.body.data.models, ["kwils-test-model"]);
      assert.equal(seenAuth[0], `Bearer ${providerKey}`);
      assert.equal(JSON.stringify(tested.body).includes(providerKey), false);

      const providers = await request(context.app)
        .get("/admin/ai-providers")
        .expect(200);
      const persisted = providers.body.data.providers.find((provider: { providerId: string }) =>
        provider.providerId === "local-encrypted"
      );
      assert.equal(persisted.lastConnectionTest.status, "connected");
      assert.equal(typeof persisted.lastConnectionTest.testedAt, "string");
      assert.equal(typeof persisted.lastConnectionTest.latencyMs, "number");
      assert.equal(persisted.lastConnectionTest.modelCount, 1);
      assert.equal(persisted.lastConnectionTest.message, "Provider 连接测试通过，已读取模型列表元数据。");
      assert.equal(JSON.stringify(persisted.lastConnectionTest).includes(providerKey), false);

      const audit = await request(context.app)
        .get("/admin/ai-providers/audit")
        .expect(200);
      assert.equal(JSON.stringify(audit.body).includes(providerKey), false);
      assert.ok(audit.body.data.logs.some((log: { providerId: string; action: string; result: string }) =>
        log.providerId === "local-encrypted" && log.action === "test" && log.result === "success"
      ));
    } finally {
      if (previousSecretKey === undefined) {
        delete process.env.KWILS_AI_PROVIDER_SECRET_KEY;
      } else {
        process.env.KWILS_AI_PROVIDER_SECRET_KEY = previousSecretKey;
      }
      await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    }
  });

  it("blocks built-in provider deletion, allows custom deletion, and keeps routes behind x-admin-token", async () => {
    const previousToken = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "provider-admin-token";
    try {
      const context = ctx();
      await request(context.app).get("/admin/ai-providers").expect(401);

      await request(context.app)
        .post("/admin/ai-providers")
        .set("x-admin-token", "provider-admin-token")
        .send({
          providerId: "custom-delete",
          providerName: "Delete Me",
          type: "custom",
          baseUrl: "https://delete.example.com/v1",
          defaultModel: "delete-chat",
          availableModels: ["delete-chat"],
          enabled: true
        })
        .expect(201);

      await request(context.app)
        .delete("/admin/ai-providers/deepseek")
        .set("x-admin-token", "provider-admin-token")
        .expect(400);

      await request(context.app)
        .delete("/admin/ai-providers/custom-delete")
        .set("x-admin-token", "provider-admin-token")
        .expect(200);
    } finally {
      if (previousToken === undefined) {
        delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      } else {
        process.env.KWILS_ADMIN_INTERNAL_TOKEN = previousToken;
      }
    }
  });

  it("runs chat completions through the default local encrypted provider without exposing API keys", async () => {
    const previousSecretKey = process.env.KWILS_AI_PROVIDER_SECRET_KEY;
    const localSecretKey = "local-secret-key-for-gateway-tests-32-bytes";
    const providerKey = "GATEWAY_PROVIDER_KEY_1234567890";
    const seenAuth: string[] = [];
    const seenBody: unknown[] = [];
    const server = http.createServer((req, res) => {
      let raw = "";
      req.on("data", (chunk) => { raw += chunk; });
      req.on("end", () => {
        seenAuth.push(req.headers.authorization ?? "");
        seenBody.push(raw ? JSON.parse(raw) : {});
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({
          id: "chatcmpl-kwils-test",
          model: "kwils-chat",
          choices: [{ message: { content: "{\"summary\":\"羽毛球训练任务已准备\"}" } }],
          usage: { prompt_tokens: 12, completion_tokens: 7, total_tokens: 19 }
        }));
      });
    });

    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const address = server.address();
    assert.ok(address && typeof address === "object");

    process.env.KWILS_AI_PROVIDER_SECRET_KEY = localSecretKey;
    try {
      const context = ctx();
      const baseUrl = `http://127.0.0.1:${address.port}/v1`;

      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-default",
          providerName: "Gateway Default Provider",
          type: "custom",
          baseUrl,
          apiKey: providerKey,
          defaultModel: "kwils-chat",
          availableModels: ["kwils-chat"],
          supportsJsonMode: true,
          enabled: true,
          isDefault: true
        })
        .expect(201);

      const response = await request(context.app)
        .post("/admin/ai-gateway/chat-completions")
        .send({
          systemPrompt: "你是 Kwils 后台运营助手。",
          userPrompt: "生成训练任务准备摘要。",
          responseFormat: "json_object"
        })
        .expect(200);

      assert.equal(response.body.data.ok, true);
      assert.equal(response.body.data.providerId, "gateway-default");
      assert.equal(response.body.data.model, "kwils-chat");
      assert.equal(response.body.data.content, "{\"summary\":\"羽毛球训练任务已准备\"}");
      assert.deepEqual(response.body.data.usage, {
        promptTokens: 12,
        completionTokens: 7,
        totalTokens: 19
      });
      assert.equal(response.body.data.costEstimateUsd, null);
      assert.equal(seenAuth[0], `Bearer ${providerKey}`);
      assert.equal(JSON.stringify(seenBody[0]).includes("kwils-chat"), true);
      assert.equal(JSON.stringify(seenBody[0]).includes("json_object"), true);
      assert.equal(JSON.stringify(response.body).includes(providerKey), false);

      const audit = await request(context.app)
        .get("/admin/ai-providers/audit")
        .expect(200);
      assert.equal(JSON.stringify(audit.body).includes(providerKey), false);
      assert.ok(audit.body.data.logs.some((log: { providerId: string; action: string; result: string; detail: string }) =>
        log.providerId === "gateway-default" &&
        log.action === "invoke" &&
        log.result === "success" &&
        log.detail.includes("totalTokens=19")
      ));
    } finally {
      if (previousSecretKey === undefined) {
        delete process.env.KWILS_AI_PROVIDER_SECRET_KEY;
      } else {
        process.env.KWILS_AI_PROVIDER_SECRET_KEY = previousSecretKey;
      }
      await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    }
  });

  it("falls back to another configured provider when the default chat completion request fails", async () => {
    const previousSecretKey = process.env.KWILS_AI_PROVIDER_SECRET_KEY;
    const localSecretKey = "local-secret-key-for-fallback-tests-32-bytes";
    const primaryKey = "GATEWAY_PRIMARY_KEY_1234567890";
    const backupKey = "GATEWAY_BACKUP_KEY_1234567890";
    const seenAuth: string[] = [];
    const seenPaths: string[] = [];
    const server = http.createServer((req, res) => {
      seenAuth.push(req.headers.authorization ?? "");
      seenPaths.push(req.url ?? "");
      if ((req.url ?? "").startsWith("/primary/")) {
        res.writeHead(500, { "content-type": "application/json" });
        res.end(JSON.stringify({ error: { message: "primary unavailable" } }));
        return;
      }
      let raw = "";
      req.on("data", (chunk) => { raw += chunk; });
      req.on("end", () => {
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({
          id: "chatcmpl-kwils-fallback-test",
          model: "backup-chat",
          choices: [{ message: { content: "备用 Provider 已接管" } }],
          usage: { prompt_tokens: 6, completion_tokens: 4, total_tokens: 10 }
        }));
      });
    });

    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const address = server.address();
    assert.ok(address && typeof address === "object");

    process.env.KWILS_AI_PROVIDER_SECRET_KEY = localSecretKey;
    try {
      const context = ctx();
      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-primary",
          providerName: "Gateway Primary Provider",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/primary`,
          apiKey: primaryKey,
          defaultModel: "primary-chat",
          availableModels: ["primary-chat"],
          supportsJsonMode: true,
          enabled: true,
          isDefault: true
        })
        .expect(201);

      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-backup",
          providerName: "Gateway Backup Provider",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/backup`,
          apiKey: backupKey,
          defaultModel: "backup-chat",
          availableModels: ["backup-chat"],
          supportsJsonMode: true,
          enabled: true,
          isDefault: false
        })
        .expect(201);

      const response = await request(context.app)
        .post("/admin/ai-gateway/chat-completions")
        .send({
          systemPrompt: "你是 Kwils 后台运营助手。",
          userPrompt: "生成兜底调用摘要。"
        })
        .expect(200);

      assert.equal(response.body.data.ok, true);
      assert.equal(response.body.data.providerId, "gateway-backup");
      assert.equal(response.body.data.model, "backup-chat");
      assert.equal(response.body.data.content, "备用 Provider 已接管");
      assert.deepEqual(response.body.data.usage, {
        promptTokens: 6,
        completionTokens: 4,
        totalTokens: 10
      });
      assert.deepEqual(seenPaths, ["/primary/chat/completions", "/backup/chat/completions"]);
      assert.deepEqual(seenAuth, [`Bearer ${primaryKey}`, `Bearer ${backupKey}`]);
      assert.equal(JSON.stringify(response.body).includes(primaryKey), false);
      assert.equal(JSON.stringify(response.body).includes(backupKey), false);

      const audit = await request(context.app)
        .get("/admin/ai-providers/audit")
        .expect(200);
      assert.equal(JSON.stringify(audit.body).includes(primaryKey), false);
      assert.equal(JSON.stringify(audit.body).includes(backupKey), false);
      assert.ok(audit.body.data.logs.some((log: { providerId: string; action: string; result: string; detail: string }) =>
        log.providerId === "gateway-primary" &&
        log.action === "invoke" &&
        log.result === "failed" &&
        log.detail.includes("HTTP 500")
      ));
      assert.ok(audit.body.data.logs.some((log: { providerId: string; action: string; result: string; detail: string }) =>
        log.providerId === "gateway-backup" &&
        log.action === "invoke" &&
        log.result === "success" &&
        log.detail.includes("totalTokens=10")
      ));
    } finally {
      if (previousSecretKey === undefined) {
        delete process.env.KWILS_AI_PROVIDER_SECRET_KEY;
      } else {
        process.env.KWILS_AI_PROVIDER_SECRET_KEY = previousSecretKey;
      }
      await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    }
  });

  it("can disable automatic AI gateway fallback for a single smoke request", async () => {
    const previousSecretKey = process.env.KWILS_AI_PROVIDER_SECRET_KEY;
    const localSecretKey = "local-secret-key-for-no-fallback-tests-32-bytes";
    const primaryKey = "GATEWAY_PRIMARY_KEY_1234567890";
    const backupKey = "GATEWAY_BACKUP_KEY_1234567890";
    const seenAuth: string[] = [];
    const seenPaths: string[] = [];
    const server = http.createServer((req, res) => {
      seenAuth.push(req.headers.authorization ?? "");
      seenPaths.push(req.url ?? "");
      if ((req.url ?? "").startsWith("/primary/")) {
        res.writeHead(500, { "content-type": "application/json" });
        res.end(JSON.stringify({ error: { message: "primary unavailable" } }));
        return;
      }
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({
        id: "chatcmpl-kwils-should-not-run",
        model: "backup-chat",
        choices: [{ message: { content: "备用 Provider 不应被调用" } }],
        usage: { prompt_tokens: 6, completion_tokens: 4, total_tokens: 10 }
      }));
    });

    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const address = server.address();
    assert.ok(address && typeof address === "object");

    process.env.KWILS_AI_PROVIDER_SECRET_KEY = localSecretKey;
    try {
      const context = ctx();
      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-primary-no-fallback",
          providerName: "Gateway Primary Provider",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/primary`,
          apiKey: primaryKey,
          defaultModel: "primary-chat",
          availableModels: ["primary-chat"],
          supportsJsonMode: true,
          enabled: true,
          isDefault: true
        })
        .expect(201);

      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-backup-no-fallback",
          providerName: "Gateway Backup Provider",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/backup`,
          apiKey: backupKey,
          defaultModel: "backup-chat",
          availableModels: ["backup-chat"],
          supportsJsonMode: true,
          enabled: true,
          isDefault: false
        })
        .expect(201);

      const response = await request(context.app)
        .post("/admin/ai-gateway/chat-completions")
        .send({
          systemPrompt: "你是 Kwils 后台运营助手。",
          userPrompt: "只测试默认 Provider,不要切备用。",
          fallbackMode: "off"
        })
        .expect(200);

      assert.equal(response.body.data.ok, false);
      assert.equal(response.body.data.providerId, "gateway-primary-no-fallback");
      assert.equal(response.body.data.status, "request_failed");
      assert.equal(response.body.data.content, "");
      assert.deepEqual(seenPaths, ["/primary/chat/completions"]);
      assert.deepEqual(seenAuth, [`Bearer ${primaryKey}`]);
      assert.equal(JSON.stringify(response.body).includes(primaryKey), false);
      assert.equal(JSON.stringify(response.body).includes(backupKey), false);

      const audit = await request(context.app)
        .get("/admin/ai-providers/audit")
        .expect(200);
      assert.ok(audit.body.data.logs.some((log: { providerId: string; action: string; result: string; detail: string }) =>
        log.providerId === "gateway-primary-no-fallback" &&
        log.action === "invoke" &&
        log.result === "failed" &&
        log.detail.includes("HTTP 500")
      ));
      assert.equal(audit.body.data.logs.some((log: { providerId: string; action: string }) =>
        log.providerId === "gateway-backup-no-fallback" && log.action === "invoke"
      ), false);
    } finally {
      if (previousSecretKey === undefined) {
        delete process.env.KWILS_AI_PROVIDER_SECRET_KEY;
      } else {
        process.env.KWILS_AI_PROVIDER_SECRET_KEY = previousSecretKey;
      }
      await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    }
  });

  it("uses provider fallback priority before provider name when choosing a backup", async () => {
    const previousSecretKey = process.env.KWILS_AI_PROVIDER_SECRET_KEY;
    const localSecretKey = "local-secret-key-for-priority-tests-32-bytes";
    const primaryKey = "GATEWAY_PRIORITY_PRIMARY_KEY";
    const lowPriorityKey = "GATEWAY_PRIORITY_LOW_KEY";
    const highPriorityKey = "GATEWAY_PRIORITY_HIGH_KEY";
    const seenPaths: string[] = [];
    const server = http.createServer((req, res) => {
      seenPaths.push(req.url ?? "");
      if ((req.url ?? "").startsWith("/primary/")) {
        res.writeHead(500, { "content-type": "application/json" });
        res.end(JSON.stringify({ error: { message: "primary unavailable" } }));
        return;
      }
      res.writeHead(200, { "content-type": "application/json" });
      res.end(JSON.stringify({
        id: "chatcmpl-kwils-priority-test",
        model: (req.url ?? "").startsWith("/high/") ? "high-chat" : "low-chat",
        choices: [{ message: { content: (req.url ?? "").startsWith("/high/") ? "高优先级备用 Provider 已接管" : "低优先级备用 Provider 已接管" } }],
        usage: { prompt_tokens: 5, completion_tokens: 4, total_tokens: 9 }
      }));
    });

    await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
    const address = server.address();
    assert.ok(address && typeof address === "object");

    process.env.KWILS_AI_PROVIDER_SECRET_KEY = localSecretKey;
    try {
      const context = ctx();
      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-priority-primary",
          providerName: "Gateway Priority Primary",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/primary`,
          apiKey: primaryKey,
          defaultModel: "primary-chat",
          fallbackPriority: 10,
          enabled: true,
          isDefault: true
        })
        .expect(201);

      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-priority-low",
          providerName: "AAA Low Priority Backup",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/low`,
          apiKey: lowPriorityKey,
          defaultModel: "low-chat",
          fallbackPriority: 90,
          enabled: true
        })
        .expect(201);

      await request(context.app)
        .post("/admin/ai-providers")
        .send({
          providerId: "gateway-priority-high",
          providerName: "ZZZ High Priority Backup",
          type: "custom",
          baseUrl: `http://127.0.0.1:${address.port}/high`,
          apiKey: highPriorityKey,
          defaultModel: "high-chat",
          fallbackPriority: 20,
          enabled: true
        })
        .expect(201);

      const providers = await request(context.app).get("/admin/ai-providers").expect(200);
      assert.equal(
        providers.body.data.providers.find((provider: { providerId: string; fallbackPriority: number }) => provider.providerId === "gateway-priority-high").fallbackPriority,
        20
      );

      const response = await request(context.app)
        .post("/admin/ai-gateway/chat-completions")
        .send({
          systemPrompt: "你是 Kwils 后台运营助手。",
          userPrompt: "按 fallback 优先级选择备用 Provider。"
        })
        .expect(200);

      assert.equal(response.body.data.ok, true);
      assert.equal(response.body.data.providerId, "gateway-priority-high");
      assert.equal(response.body.data.model, "high-chat");
      assert.equal(response.body.data.content, "高优先级备用 Provider 已接管");
      assert.deepEqual(seenPaths, ["/primary/chat/completions", "/high/chat/completions"]);
    } finally {
      if (previousSecretKey === undefined) {
        delete process.env.KWILS_AI_PROVIDER_SECRET_KEY;
      } else {
        process.env.KWILS_AI_PROVIDER_SECRET_KEY = previousSecretKey;
      }
      await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    }
  });

  it("keeps AI gateway blocked when the selected provider has no usable server-side secret", async () => {
    const context = ctx();

    const response = await request(context.app)
      .post("/admin/ai-gateway/chat-completions")
      .send({
        providerId: "deepseek",
        systemPrompt: "system",
        userPrompt: "hello"
      })
      .expect(200);

    assert.equal(response.body.data.ok, false);
    assert.equal(response.body.data.status, "missing_api_key");
    assert.equal(JSON.stringify(response.body).includes("DEMO_"), false);
    assert.equal(JSON.stringify(response.body).includes("sk-"), false);
  });
});

describe("release-check 单项持久化 + 审计历史", { concurrency: false }, () => {
  it("GET items 返回行;PATCH 更新单项并落库 evidence/updatedBy", async () => {
    const c = ctx();
    const items = await request(c.app).get("/admin/release-check/items").expect(200);
    assert.ok(Array.isArray(items.body.data.items));
    assert.ok(items.body.data.items.some((r: { id: string }) => r.id === "rc-ios"));

    const patched = await request(c.app)
      .patch("/admin/release-check/items/rc-ios")
      .send({ status: "通过", owner: "iOS", evidence: "真机 17 已跑通采集→上传→AI", updatedBy: "发布经理" })
      .expect(200);
    assert.equal(patched.body.data.item.status, "通过");
    assert.equal(patched.body.data.item.evidence, "真机 17 已跑通采集→上传→AI");
    assert.equal(patched.body.data.item.updated_by, "发布经理");

    const after = await request(c.app).get("/admin/release-check/items").expect(200);
    const row = after.body.data.items.find((r: { id: string }) => r.id === "rc-ios");
    assert.equal(row.status, "通过");
    assert.equal(row.updated_by, "发布经理");
  });

  it("每次 PATCH 追加一条审计历史;history 最新在前", async () => {
    const c = ctx();
    await request(c.app).patch("/admin/release-check/items/rc-ios").send({ status: "P1 跟进", evidence: "待真机复测", updatedBy: "A" }).expect(200);
    await request(c.app).patch("/admin/release-check/items/rc-ios").send({ status: "通过", evidence: "真机通过", updatedBy: "B" }).expect(200);

    const hist = await request(c.app).get("/admin/release-check/items/rc-ios/history").expect(200);
    const rows = hist.body.data.history as Array<{ status: string; updated_by: string; created_at: string }>;
    assert.equal(rows.length, 2);
    assert.equal(rows[0].status, "通过");
    assert.equal(rows[0].updated_by, "B");
    assert.equal(rows[1].status, "P1 跟进");
    assert.ok(rows[0].created_at >= rows[1].created_at);
  });

  it("严格校验:非法 status 400、缺 updatedBy 400、未知 id 404(PATCH 与 history)", async () => {
    const c = ctx();
    await request(c.app).patch("/admin/release-check/items/rc-ios").send({ status: "上线吧", updatedBy: "A" }).expect(400);
    await request(c.app).patch("/admin/release-check/items/rc-ios").send({ status: "通过" }).expect(400);
    await request(c.app).patch("/admin/release-check/items/does-not-exist").send({ status: "通过", updatedBy: "A" }).expect(404);
    await request(c.app).get("/admin/release-check/items/does-not-exist/history").expect(404);
  });

  it("evidence/notes/updatedBy 入库前再脱敏,token/API key 不进库与历史", async () => {
    const c = ctx();
    const patched = await request(c.app)
      .patch("/admin/release-check/items/rc-api")
      .send({ status: "通过", evidence: "x-admin-token: abcdefghijklmnopqrstuvwxyz123456 sk-supersecrettoken1234567890", updatedBy: "ops" })
      .expect(200);
    assert.ok(!patched.body.data.item.evidence.includes("abcdefghijklmnopqrstuvwxyz123456"));
    assert.ok(!patched.body.data.item.evidence.includes("sk-supersecrettoken1234567890"));

    const hist = await request(c.app).get("/admin/release-check/items/rc-api/history").expect(200);
    assert.ok(!hist.body.data.history[0].evidence.includes("sk-supersecrettoken1234567890"));
  });

  it("配置 token 后 无/错 token 401,正确 token 200", async () => {
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      const c = ctx();
      await request(c.app).get("/admin/release-check/items").expect(401);
      await request(c.app).patch("/admin/release-check/items/rc-ios").send({ status: "通过", updatedBy: "A" }).expect(401);
      await request(c.app).get("/admin/release-check/items/rc-ios/history").expect(401);
      await request(c.app).get("/admin/release-check/items").set("x-admin-token", "secret-token").expect(200);
      await request(c.app).patch("/admin/release-check/items/rc-ios").set("x-admin-token", "secret-token").send({ status: "通过", updatedBy: "A" }).expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });
});

describe("runtime health 探活(运行环境诊断)", { concurrency: false }, () => {
  it("返回 ok + oss.configured 布尔 + storageQuotaBytes,且不回传任何 OSS secret 值", async () => {
    const saved = {
      region: process.env.OSS_REGION, key: process.env.OSS_ACCESS_KEY_ID,
      secret: process.env.OSS_ACCESS_KEY_SECRET, bucket: process.env.OSS_BUCKET,
    };
    process.env.OSS_REGION = "oss-cn-test";
    process.env.OSS_ACCESS_KEY_ID = "AK_SHOULD_NOT_LEAK_123";
    process.env.OSS_ACCESS_KEY_SECRET = "SECRET_SHOULD_NOT_LEAK_456";
    process.env.OSS_BUCKET = "kwils-test";
    try {
      const c = ctx();
      const res = await request(c.app).get("/admin/runtime/health").expect(200);
      assert.equal(res.body.data.ok, true);
      assert.equal(res.body.data.oss.configured, true);
      assert.ok(typeof res.body.data.storageQuotaBytes === "number");
      const raw = JSON.stringify(res.body);
      assert.ok(!raw.includes("AK_SHOULD_NOT_LEAK_123"), "不得回传 OSS AccessKeyId");
      assert.ok(!raw.includes("SECRET_SHOULD_NOT_LEAK_456"), "不得回传 OSS Secret");
    } finally {
      for (const [k, v] of [["OSS_REGION", saved.region], ["OSS_ACCESS_KEY_ID", saved.key], ["OSS_ACCESS_KEY_SECRET", saved.secret], ["OSS_BUCKET", saved.bucket]] as const) {
        if (v === undefined) delete process.env[k]; else process.env[k] = v;
      }
    }
  });

  it("OSS 未配齐时 oss.configured=false", async () => {
    const saved = process.env.OSS_REGION;
    delete process.env.OSS_REGION;
    try {
      const c = ctx();
      const res = await request(c.app).get("/admin/runtime/health").expect(200);
      assert.equal(res.body.data.oss.configured, false);
    } finally {
      if (saved === undefined) delete process.env.OSS_REGION; else process.env.OSS_REGION = saved;
    }
  });

  it("配置 token 后 无/错 token 401,正确 token 200", async () => {
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      const c = ctx();
      await request(c.app).get("/admin/runtime/health").expect(401);
      await request(c.app).get("/admin/runtime/health").set("x-admin-token", "wrong").expect(401);
      await request(c.app).get("/admin/runtime/health").set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });
});

describe("直播中继生产可用性诊断 /admin/live/readiness", { concurrency: false }, () => {
  it("未显式配置 PUBLIC_RTMP_HOST(用默认 host)→ BLOCKED + usesDefaultRtmpHost,且不泄露 secret", async () => {
    const saved = process.env.PUBLIC_RTMP_HOST;
    delete process.env.PUBLIC_RTMP_HOST;
    try {
      const c = ctx();
      const res = await request(c.app).get("/admin/live/readiness").expect(200);
      const d = res.body.data;
      assert.equal(d.usesDefaultRtmpHost, true);
      assert.equal(d.rtmpHostConfiguredExplicitly, false);
      assert.equal(d.publicRtmpHostDisplay, "api.kwils.cn");
      assert.equal(d.overall, "BLOCKED");
      assert.ok(d.blockers.some((b: string) => b.includes("PUBLIC_RTMP_HOST")));
      assert.equal(d.ingestRouteAvailable, true);
      assert.equal(d.restreamRouteAvailable, true);
      assert.equal(d.dvrHookRouteAvailable, true);
      // 绝不泄露任何 secret / streamKey。
      const raw = JSON.stringify(res.body);
      for (const s of ["KWILS_ADMIN_INTERNAL_TOKEN", "x-admin-token", "OSS_ACCESS_KEY_SECRET", "test-secret", "streamKey"]) {
        assert.ok(!raw.includes(s), `readiness 不得包含 ${s}`);
      }
    } finally {
      if (saved === undefined) delete process.env.PUBLIC_RTMP_HOST; else process.env.PUBLIC_RTMP_HOST = saved;
    }
  });

  it("显式配置 PUBLIC_RTMP_HOST + OSS → 不再因 host 而 BLOCKED,显示 host-only", async () => {
    const savedHost = process.env.PUBLIC_RTMP_HOST;
    const savedOss = { r: process.env.OSS_REGION, k: process.env.OSS_ACCESS_KEY_ID, s: process.env.OSS_ACCESS_KEY_SECRET, b: process.env.OSS_BUCKET };
    process.env.PUBLIC_RTMP_HOST = "rtmp://live.example.com:1935";
    process.env.OSS_REGION = "oss-cn-test"; process.env.OSS_ACCESS_KEY_ID = "AK"; process.env.OSS_ACCESS_KEY_SECRET = "SK"; process.env.OSS_BUCKET = "b";
    try {
      const c = ctx();
      const res = await request(c.app).get("/admin/live/readiness").expect(200);
      const d = res.body.data;
      assert.equal(d.rtmpHostConfiguredExplicitly, true);
      assert.equal(d.usesDefaultRtmpHost, false);
      assert.equal(d.publicRtmpHostDisplay, "live.example.com");
      assert.equal(d.storageConfigured, true);
      assert.notEqual(d.overall, "BLOCKED");
    } finally {
      if (savedHost === undefined) delete process.env.PUBLIC_RTMP_HOST; else process.env.PUBLIC_RTMP_HOST = savedHost;
      for (const [k, v] of [["OSS_REGION", savedOss.r], ["OSS_ACCESS_KEY_ID", savedOss.k], ["OSS_ACCESS_KEY_SECRET", savedOss.s], ["OSS_BUCKET", savedOss.b]] as const) {
        if (v === undefined) delete process.env[k]; else process.env[k] = v;
      }
    }
  });

  it("配置 token 后 无/错 token 401,正确 token 200", async () => {
    const prev = process.env.KWILS_ADMIN_INTERNAL_TOKEN;
    process.env.KWILS_ADMIN_INTERNAL_TOKEN = "secret-token";
    try {
      const c = ctx();
      await request(c.app).get("/admin/live/readiness").expect(401);
      await request(c.app).get("/admin/live/readiness").set("x-admin-token", "wrong").expect(401);
      await request(c.app).get("/admin/live/readiness").set("x-admin-token", "secret-token").expect(200);
    } finally {
      if (prev === undefined) delete process.env.KWILS_ADMIN_INTERNAL_TOKEN;
      else process.env.KWILS_ADMIN_INTERNAL_TOKEN = prev;
    }
  });
});
