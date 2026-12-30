import fs from "node:fs";
import path from "node:path";
import { createCipheriv, createDecipheriv, createHash, randomBytes, randomUUID } from "node:crypto";
import { DatabaseSync } from "node:sqlite";
import { env } from "../config/env.js";

type UserRow = {
  id: string;
  account_number: string | null;
  email: string | null;
  password_hash: string;
  nickname: string;
  status: string;
  created_at: string;
};

type ProfileRow = {
  user_id: string;
  username: string;
  display_name: string;
  avatar_path: string | null;
  bio: string;
  created_at: string;
  updated_at: string;
};

type SubscriptionRow = {
  id: string;
  user_id: string;
  status: string;
  plan_id: string;
  plan_name: string;
  provider: string;
  source: string;
  entitlements_json: string;
  cloud_quota_bytes: number;
  started_at: string | null;
  expires_at: string | null;
  created_at: string;
  updated_at: string;
};

type VideoRow = {
  id: string;
  title: string;
  court_name: string;
  duration_seconds: number;
  status: string;
  created_at: string;
  size_bytes: number;
};

type VideoFileRow = {
  id: string;
  user_id: string;
  storage_filename: string;
  mime_type: string;
  duration_seconds: number;
};

export type ClaimedMediaProcessingJob = {
  jobId: string;
  userId: string;
  videoId: string;
  variantId: string;
  idempotencyKey: string;
  sourceStorageFilename: string;
  sourceMimeType: string;
  processorVersion: string;
};

export type CommunityRenditionFiles = {
  hlsManifestPath: string | null;
  proxyPath: string | null;
};

type UserFileRow = {
  id: string;
  user_id: string;
  kind: string;
  title: string;
  storage_filename: string;
  mime_type: string;
  size_bytes: number;
  created_at: string;
};

export type DevicePairingResult =
  | { status: "paired"; binding: Record<string, unknown> }
  | { status: "device_not_found" | "challenge_missing" | "challenge_expired" | "wrong_code" };

export type AccountDeletionFiles = {
  videos: Array<{ storageFilename: string; coverFilename: string | null }>;
  images: string[];
  aiExports: string[];
};

export type DeletedVideoFiles = {
  storageFilename: string;
  coverFilename: string | null;
  aiExportFilenames: string[];
};

export type ReleaseReviewDecision = "pending" | "accepted" | "rejected" | "needs_changes";

export type MediaReleaseEvidenceRow = {
  id: string;
  archived_at: string;
  operator: string;
  environment: string;
  conclusion: string;
  ready: number;
  blocker_count: number;
  warning_count: number;
  evidence_text: string;
  summary_json: string;
  reviewer: string;
  review_decision: ReleaseReviewDecision;
  review_note: string;
  reviewed_at: string;
};

export type MediaReleaseEvidenceReviewRow = {
  id: string;
  evidence_id: string;
  reviewer: string;
  decision: ReleaseReviewDecision;
  note: string;
  created_at: string;
};

export type ReleaseCheckHistoryRow = {
  id: string;
  item_id: string;
  status: string;
  severity: string;
  owner: string;
  evidence: string;
  notes: string;
  updated_by: string;
  created_at: string;
};

export type AIProviderConfigInput = {
  providerId: string;
  providerName: string;
  type: string;
  baseUrl?: string;
  apiKey?: string;
  defaultModel?: string;
  fallbackModel?: string;
  fallbackPriority?: number;
  availableModels?: string[];
  temperature?: number;
  maxTokens?: number;
  supportsToolCalling?: boolean;
  supportsVision?: boolean;
  supportsFileUpload?: boolean;
  supportsJsonMode?: boolean;
  enabled?: boolean;
  isDefault?: boolean;
  custom?: boolean;
};

export type AIProviderConfigPatch = Partial<Omit<AIProviderConfigInput, "providerId" | "custom">>;

export type AIProviderRow = {
  provider_id: string;
  provider_name: string;
  type: string;
  base_url: string;
  api_key_masked: string;
  api_key_ref: string;
  default_model: string;
  fallback_model: string;
  fallback_priority: number;
  available_models_json: string;
  temperature: number;
  max_tokens: number;
  supports_tool_calling: number;
  supports_vision: number;
  supports_file_upload: number;
  supports_json_mode: number;
  enabled: number;
  is_default: number;
  custom: number;
  last_test_status: string;
  last_tested_at: string;
  last_test_latency_ms: number | null;
  last_test_model_count: number;
  last_test_message: string;
  created_at: string;
  updated_at: string;
};

export type AIProviderAuditRow = {
  id: string;
  at: string;
  actor: string;
  action: string;
  provider_id: string;
  provider_name: string;
  changed_fields_json: string;
  result: string;
  detail: string;
};

export type AIProviderDTO = {
  providerId: string;
  providerName: string;
  type: string;
  baseUrl: string;
  apiKeyMasked: string;
  apiKeyConfigured: boolean;
  secretStorage: "missing" | "kms_pending" | "local_encrypted";
  defaultModel: string;
  fallbackModel: string;
  fallbackPriority: number;
  availableModels: string[];
  temperature: number;
  maxTokens: number;
  supportsToolCalling: boolean;
  supportsVision: boolean;
  supportsFileUpload: boolean;
  supportsJsonMode: boolean;
  enabled: boolean;
  isDefault: boolean;
  custom: boolean;
  lastConnectionTest: {
    status: string;
    testedAt: string;
    latencyMs: number | null;
    modelCount: number;
    message: string;
  } | null;
  createdAt: string;
  updatedAt: string;
};

export type AIProviderAuditDTO = {
  id: string;
  at: string;
  actor: string;
  action: string;
  providerId: string;
  providerName: string;
  changedFields: string[];
  result: string;
  detail: string;
};

type PostRow = {
  id: string;
  video_id: string | null;
  title: string;
  content: string;
  category: string;
  status: string;
  moderation_state: string;
  visibility: string;
  location: string | null;
  updated_at: string;
  media_variant_id: string | null;
  media_variant: string | null;
  media_status: string | null;
  hls_container: string | null;
  hls_storage_path: string | null;
  proxy_storage_path: string | null;
  proxy_status: string | null;
  topics_json: string;
  image_media_json: string;
  author_id: string;
  author: string;
  author_avatar_path: string | null;
  created_at: string;
  like_count: number;
  comment_count: number;
  favorite_count: number;
  liked_by_me: number;
  favorited_by_me: number;
  following_author: number;
  has_video_cover: number;
};

type VideoCoverFileRow = {
  video_id: string;
  storage_filename: string;
  mime_type: string;
};

type CommentRow = {
  id: string;
  post_id: string;
  author: string;
  content: string;
  created_at: string;
};

type AIJobRow = {
  id: string;
  user_id: string | null;
  video_id: string | null;
  kind: string;
  status: string;
  input_json: string;
  error_message: string | null;
  created_at: string;
  updated_at: string;
  result_json: string | null;
  result_created_at: string | null;
};

type AIJobEventRow = {
  id: string;
  job_id: string;
  status: string;
  message: string | null;
  created_at: string;
};

type HighlightClipFileRow = {
  id: string;
  title: string;
  duration_seconds: number;
  storage_filename: string | null;
  cover_filename: string | null;
  status: string;
  user_id: string | null;
};

type AdminGenericRow = {
  slug: string;
  id: string;
  data_json: string;
  updated_at: string;
};

export type StoredVideoInput = {
  userId: string;
  title: string;
  courtName: string;
  durationSeconds: number;
  storageFilename: string;
  mimeType: string;
  sizeBytes: number;
};

export class KwilsDatabase {
  private readonly database: DatabaseSync;

  constructor(databasePath: string) {
    if (databasePath !== ":memory:") {
      fs.mkdirSync(path.dirname(databasePath), { recursive: true });
    }
    this.database = new DatabaseSync(databasePath);
    this.database.exec(loadSchema());
    this.runMigrations();
    this.ensureAIProviderSeeds();
  }

  createUser(input: {
    id: string;
    accountNumber?: string;
    email?: string;
    passwordHash: string;
    nickname: string;
  }): UserRow {
    const createdAt = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO users (id, account_number, email, password_hash, nickname, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
    `).run(
      input.id,
      input.accountNumber ?? null,
      input.email ?? null,
      input.passwordHash,
      input.nickname,
      createdAt
    );
    this.ensureProfileRow({
      id: input.id,
      account_number: input.accountNumber ?? null,
      email: input.email ?? null,
      password_hash: input.passwordHash,
      nickname: input.nickname,
      status: "active",
      created_at: createdAt,
    });
    this.ensureSubscriptionRow(input.id);
    return this.findUserById(input.id)!;
  }

  findUserByEmail(email: string): UserRow | undefined {
    return this.database.prepare("SELECT * FROM users WHERE email = ? COLLATE NOCASE")
      .get(email) as UserRow | undefined;
  }

  findUserByAccountNumber(accountNumber: string): UserRow | undefined {
    return this.database.prepare("SELECT * FROM users WHERE account_number = ?")
      .get(accountNumber) as UserRow | undefined;
  }

  findUserById(id: string): UserRow | undefined {
    return this.database.prepare("SELECT * FROM users WHERE id = ?")
      .get(id) as UserRow | undefined;
  }

  profile(userId: string) {
    const user = this.findUserById(userId)!;
    const profile = this.ensureProfileRow(user);
    const counts = this.database.prepare(`
      SELECT
        (SELECT COUNT(*) FROM videos WHERE user_id = ?) AS videos,
        (SELECT COUNT(*) FROM posts WHERE user_id = ?) AS posts,
        (SELECT COUNT(*) FROM post_likes WHERE user_id = ?) AS likes
    `).get(userId, userId, userId) as { videos: number; posts: number; likes: number };
    return {
      id: user.id,
      accountNumber: user.account_number,
      username: profile.username,
      displayName: profile.display_name,
      nickname: user.nickname,
      avatarPath: profile.avatar_path,
      bio: profile.bio,
      status: user.status,
      videoCount: Number(counts.videos),
      postCount: Number(counts.posts),
      likeCount: Number(counts.likes),
      createdAt: user.created_at,
      updatedAt: profile.updated_at
    };
  }

  updateProfile(userId: string, patch: {
    username?: string;
    displayName?: string;
    avatarPath?: string | null;
    bio?: string;
  }) {
    const user = this.findUserById(userId);
    if (!user) return undefined;
    const existing = this.ensureProfileRow(user);
    const nextUsername = patch.username?.trim() || existing.username;
    const nextDisplayName = patch.displayName?.trim() || existing.display_name;
    const nextBio = patch.bio?.trim() ?? existing.bio;
    const nextAvatarPath = patch.avatarPath === undefined ? existing.avatar_path : patch.avatarPath;
    const updatedAt = new Date().toISOString();

    this.database.prepare(`
      UPDATE profiles
      SET username = ?, display_name = ?, avatar_path = ?, bio = ?, updated_at = ?
      WHERE user_id = ?
    `).run(nextUsername, nextDisplayName, nextAvatarPath, nextBio, updatedAt, userId);

    if (patch.displayName?.trim()) {
      this.database.prepare("UPDATE users SET nickname = ? WHERE id = ?").run(nextDisplayName, userId);
    }

    return this.profile(userId);
  }

  deleteUserAccount(userId: string): boolean {
    const result = this.database.prepare("DELETE FROM users WHERE id = ?").run(userId);
    return Number(result.changes) > 0;
  }

  subscription(userId: string) {
    const row = this.ensureSubscriptionRow(userId);
    return {
      id: row.id,
      status: row.status,
      planId: row.plan_id,
      planName: row.plan_name,
      provider: row.provider,
      source: row.source,
      entitlements: parseStringArray(row.entitlements_json),
      cloudQuotaBytes: Number(row.cloud_quota_bytes),
      startedAt: row.started_at,
      expiresAt: row.expires_at,
      updatedAt: row.updated_at,
    };
  }

  storageQuotaBytesForUser(userId: string): number {
    return Number(this.ensureSubscriptionRow(userId).cloud_quota_bytes);
  }

  private ensureProfileRow(user: UserRow): ProfileRow {
    const existing = this.database.prepare(`
      SELECT user_id, username, display_name, avatar_path, bio, created_at, updated_at
      FROM profiles
      WHERE user_id = ?
    `).get(user.id) as ProfileRow | undefined;
    if (existing) return existing;

    const createdAt = user.created_at;
    const username = this.uniqueUsernameCandidate(user.nickname, user.id);
    this.database.prepare(`
      INSERT INTO profiles (user_id, username, display_name, avatar_path, bio, created_at, updated_at)
      VALUES (?, ?, ?, NULL, '', ?, ?)
    `).run(user.id, username, user.nickname, createdAt, createdAt);

    return this.database.prepare(`
      SELECT user_id, username, display_name, avatar_path, bio, created_at, updated_at
      FROM profiles
      WHERE user_id = ?
    `).get(user.id) as ProfileRow;
  }

  private ensureSubscriptionRow(userId: string): SubscriptionRow {
    const existing = this.database.prepare(`
      SELECT id, user_id, status, plan_id, plan_name, provider, source, entitlements_json,
             cloud_quota_bytes, started_at, expires_at, created_at, updated_at
      FROM subscriptions
      WHERE user_id = ?
    `).get(userId) as SubscriptionRow | undefined;
    if (existing) return existing;

    const now = new Date().toISOString();
    const row: SubscriptionRow = {
      id: randomUUID(),
      user_id: userId,
      status: "free",
      plan_id: "free",
      plan_name: "Free",
      provider: "backend",
      source: "local",
      entitlements_json: "[]",
      cloud_quota_bytes: env.storageQuotaBytes,
      started_at: null,
      expires_at: null,
      created_at: now,
      updated_at: now,
    };
    this.database.prepare(`
      INSERT INTO subscriptions (
        id, user_id, status, plan_id, plan_name, provider, source, entitlements_json,
        cloud_quota_bytes, started_at, expires_at, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      row.id, row.user_id, row.status, row.plan_id, row.plan_name, row.provider, row.source,
      row.entitlements_json, row.cloud_quota_bytes, row.started_at, row.expires_at, row.created_at, row.updated_at
    );
    return row;
  }

  private uniqueUsernameCandidate(displayName: string, userId: string): string {
    const base = displayName
      .trim()
      .toLowerCase()
      .replace(/[^a-z0-9_]+/g, "_")
      .replace(/^_+|_+$/g, "")
      .slice(0, 20) || "kwils";
    const suffix = userId.replace(/-/g, "").slice(0, 8);
    return `${base}_${suffix}`;
  }

  createVideo(input: StoredVideoInput) {
    const id = randomUUID();
    const createdAt = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO videos (
        id, user_id, title, court_name, duration_seconds, storage_filename,
        mime_type, size_bytes, status, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'uploaded', ?)
    `).run(
      id, input.userId, input.title, input.courtName, input.durationSeconds,
      input.storageFilename, input.mimeType, input.sizeBytes, createdAt
    );
    return this.videoById(id)!;
  }

  createVideoCover(input: { videoId: string; storageFilename: string; mimeType: string }) {
    this.database.prepare(`
      INSERT INTO video_covers (video_id, storage_filename, mime_type, created_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(video_id) DO UPDATE SET
        storage_filename = excluded.storage_filename,
        mime_type = excluded.mime_type,
        created_at = excluded.created_at
    `).run(input.videoId, input.storageFilename, input.mimeType, new Date().toISOString());
  }

  listVideos(userId: string) {
    const rows = this.database.prepare(`
      SELECT id, title, court_name, duration_seconds, status, created_at, size_bytes
      FROM videos WHERE user_id = ? ORDER BY created_at DESC
    `).all(userId) as unknown as VideoRow[];
    return rows.map(videoDTO);
  }

  videoFile(videoId: string): VideoFileRow | undefined {
    return this.database.prepare(`
      SELECT id, user_id, storage_filename, mime_type, duration_seconds
      FROM videos WHERE id = ?
    `).get(videoId.toLowerCase()) as VideoFileRow | undefined;
  }

  videoIsPublic(videoId: string): boolean {
    const row = this.database.prepare(`
      SELECT 1 AS is_public
      FROM posts
      JOIN post_media ON post_media.post_id = posts.id
      JOIN media_variants ON media_variants.id = post_media.media_variant_id
      WHERE posts.video_id = ?
        AND posts.status = 'published'
        AND posts.visibility = 'public'
        AND posts.moderation_state = 'visible'
        AND posts.deleted_at IS NULL
        AND media_variants.variant = 'community_playback'
        AND media_variants.status = 'ready'
        AND media_variants.storage_path IS NOT NULL
        AND media_variants.storage_path <> ''
      LIMIT 1
    `).get(videoId.toLowerCase()) as { is_public: number } | undefined;
    return row?.is_public === 1;
  }

  videoCoverFile(videoId: string): VideoCoverFileRow | undefined {
    return this.database.prepare(`
      SELECT video_id, storage_filename, mime_type
      FROM video_covers WHERE video_id = ?
    `).get(videoId.toLowerCase()) as VideoCoverFileRow | undefined;
  }

  // Owner-only delete. Returns the storage filenames for file cleanup, or undefined
  // if the video doesn't exist / isn't owned by the user.
  deleteVideo(videoId: string, userId: string): DeletedVideoFiles | undefined {
    const id = videoId.toLowerCase();
    const video = this.database.prepare("SELECT user_id, storage_filename FROM videos WHERE id = ?")
      .get(id) as { user_id: string; storage_filename: string } | undefined;
    if (!video || video.user_id !== userId) {
      return undefined;
    }
    const cover = this.database.prepare("SELECT storage_filename FROM video_covers WHERE video_id = ?")
      .get(id) as { storage_filename: string } | undefined;
    const highlights = this.database.prepare(`
      SELECT storage_filename, cover_filename FROM highlight_clips WHERE video_id = ?
    `).all(id) as Array<{ storage_filename: string | null; cover_filename: string | null }>;
    this.database.prepare("DELETE FROM video_segments WHERE video_id = ?").run(id);
    this.database.prepare("DELETE FROM highlight_clips WHERE video_id = ?").run(id);
    this.database.prepare("DELETE FROM video_covers WHERE video_id = ?").run(id);
    this.database.prepare("DELETE FROM videos WHERE id = ?").run(id);
    return {
      storageFilename: video.storage_filename,
      coverFilename: cover?.storage_filename ?? null,
      aiExportFilenames: highlights.flatMap((row) => [row.storage_filename, row.cover_filename])
        .filter((filename): filename is string => Boolean(filename))
    };
  }

  // ───────── 云空间:用量 + 通用文件(图片等) ─────────
  storageUsage(userId: string): {
    videoBytes: number; fileBytes: number; totalBytes: number; videoCount: number; fileCount: number;
  } {
    const v = this.database.prepare(
      "SELECT COUNT(*) AS c, COALESCE(SUM(size_bytes), 0) AS s FROM videos WHERE user_id = ?"
    ).get(userId) as { c: number; s: number };
    const f = this.database.prepare(
      "SELECT COUNT(*) AS c, COALESCE(SUM(size_bytes), 0) AS s FROM user_files WHERE user_id = ?"
    ).get(userId) as { c: number; s: number };
    const videoBytes = Number(v.s);
    const fileBytes = Number(f.s);
    return { videoBytes, fileBytes, totalBytes: videoBytes + fileBytes, videoCount: Number(v.c), fileCount: Number(f.c) };
  }

  createUserFile(input: {
    userId: string; kind: string; title: string; storageFilename: string; mimeType: string; sizeBytes: number;
  }): UserFileRow {
    const id = randomUUID();
    const createdAt = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO user_files (id, user_id, kind, title, storage_filename, mime_type, size_bytes, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    `).run(id, input.userId, input.kind, input.title, input.storageFilename, input.mimeType, input.sizeBytes, createdAt);
    return this.database.prepare("SELECT * FROM user_files WHERE id = ?").get(id) as UserFileRow;
  }

  listUserFiles(userId: string): UserFileRow[] {
    return this.database.prepare(
      "SELECT * FROM user_files WHERE user_id = ? ORDER BY created_at DESC"
    ).all(userId) as unknown as UserFileRow[];
  }

  userFile(id: string, userId: string): UserFileRow | undefined {
    const row = this.database.prepare("SELECT * FROM user_files WHERE id = ?").get(id) as UserFileRow | undefined;
    return row && row.user_id === userId ? row : undefined;
  }

  publicUserFile(id: string): UserFileRow | undefined {
    return this.database.prepare(`
      SELECT user_files.*
      FROM user_files
      JOIN post_media ON post_media.user_file_id = user_files.id
      JOIN posts ON posts.id = post_media.post_id
      WHERE user_files.id = ? AND posts.status = 'published' AND posts.moderation_state = 'visible'
        AND posts.deleted_at IS NULL AND posts.visibility IN ('public', 'unlisted')
      LIMIT 1
    `).get(id) as UserFileRow | undefined;
  }

  userFileHasPostDependencies(id: string, userId: string): boolean {
    const row = this.database.prepare(`
      SELECT 1
      FROM user_files
      JOIN post_media ON post_media.user_file_id = user_files.id
      JOIN posts ON posts.id = post_media.post_id
      WHERE user_files.id = ? AND user_files.user_id = ? AND posts.deleted_at IS NULL
      LIMIT 1
    `).get(id, userId);
    return Boolean(row);
  }

  deleteUserFile(id: string, userId: string): { storageFilename: string } | undefined {
    const row = this.userFile(id, userId);
    if (!row) return undefined;
    this.database.prepare("DELETE FROM user_files WHERE id = ?").run(id);
    return { storageFilename: row.storage_filename };
  }

  // ───────── 直播中继:推流密钥 + 转推目标 ─────────

  /** 取(或首次生成)该用户的专属推流密钥。 */
  ensureLiveStreamKey(userId: string): string {
    const existing = this.database.prepare(
      "SELECT stream_key FROM live_stream_keys WHERE user_id = ?"
    ).get(userId) as { stream_key: string } | undefined;
    if (existing) return existing.stream_key;
    const key = randomUUID().replace(/-/g, "");
    this.database.prepare(
      "INSERT INTO live_stream_keys (user_id, stream_key, created_at) VALUES (?, ?, ?)"
    ).run(userId, key, new Date().toISOString());
    return key;
  }

  /** 按推流密钥反查用户(SRS on_publish 鉴权用)。 */
  userIdForStreamKey(streamKey: string): string | undefined {
    const row = this.database.prepare(
      "SELECT user_id FROM live_stream_keys WHERE stream_key = ?"
    ).get(streamKey) as { user_id: string } | undefined;
    return row?.user_id;
  }

  upsertRestreamTarget(input: {
    userId: string; platform: string; server: string; streamKey: string; enabled: boolean;
  }): void {
    this.database.prepare(`
      INSERT INTO live_restream_targets (user_id, platform, server, stream_key, enabled, updated_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(user_id, platform) DO UPDATE SET
        server = excluded.server,
        stream_key = excluded.stream_key,
        enabled = excluded.enabled,
        updated_at = excluded.updated_at
    `).run(input.userId, input.platform, input.server, input.streamKey, input.enabled ? 1 : 0, new Date().toISOString());
  }

  listRestreamTargets(userId: string): { platform: string; server: string; streamKey: string; enabled: boolean }[] {
    const rows = this.database.prepare(
      "SELECT platform, server, stream_key, enabled FROM live_restream_targets WHERE user_id = ?"
    ).all(userId) as unknown as { platform: string; server: string; stream_key: string; enabled: number }[];
    return rows.map((r) => ({ platform: r.platform, server: r.server, streamKey: r.stream_key, enabled: r.enabled === 1 }));
  }

  /** SRS forward backend:按推流密钥取启用的转推完整地址列表。 */
  restreamUrlsForStreamKey(streamKey: string): string[] {
    const userId = this.userIdForStreamKey(streamKey);
    if (!userId) return [];
    return this.listRestreamTargets(userId)
      .filter((t) => t.enabled && t.server.toLowerCase().startsWith("rtmp"))
      .map((t) => `${t.server.replace(/\/$/, "")}/${t.streamKey}`);
  }

  createPost(input: {
    userId: string;
    title: string;
    content: string;
    category: string;
    videoId?: string;
    mediaVariant?: "community_playback";
    sourceAssetId?: string;
    sourceSessionId?: string;
    sourceHighlightId?: string;
    media?: Array<{ mediaAssetId: string; sortOrder: number; aspectRatio: number }>;
    visibility?: "private" | "unlisted" | "public";
    location?: string;
    topics?: string[];
  }) {
    const id = randomUUID();
    const createdAt = new Date().toISOString();
    const transaction = this.database.prepare("BEGIN IMMEDIATE");
    transaction.run();
    try {
      let variantId: string | null = null;
      const imageMedia = input.media ?? [];
      const uniqueImageIds = new Set(imageMedia.map((item) => item.mediaAssetId));
      const uniqueSortOrders = new Set(imageMedia.map((item) => item.sortOrder));
      if ((input.category === "images" && imageMedia.length === 0) ||
          imageMedia.length > 6 || uniqueImageIds.size !== imageMedia.length ||
          uniqueSortOrders.size !== imageMedia.length || (input.videoId && imageMedia.length > 0)) {
        throw new Error("COMMUNITY_IMAGE_MEDIA_INVALID");
      }
      for (const media of imageMedia) {
        const file = this.database.prepare(
          "SELECT id FROM user_files WHERE id = ? AND user_id = ? AND kind = 'image'"
        ).get(media.mediaAssetId, input.userId);
        if (!file) throw new Error("COMMUNITY_IMAGE_NOT_READY");
      }
      if (input.videoId) {
        if (input.mediaVariant !== "community_playback") {
          throw new Error("COMMUNITY_PLAYBACK_REQUIRED");
        }
        const video = this.database.prepare("SELECT id FROM videos WHERE id = ? AND user_id = ? AND status = 'uploaded'")
          .get(input.videoId, input.userId);
        if (!video) throw new Error("COMMUNITY_MEDIA_NOT_READY");
        const existing = this.database.prepare(`
          SELECT id FROM media_variants
          WHERE user_id = ? AND video_id = ? AND variant = 'community_playback' AND status = 'ready'
            AND storage_path IS NOT NULL AND storage_path <> ''
        `).get(input.userId, input.videoId) as { id: string } | undefined;
        if (!existing) throw new Error("COMMUNITY_MEDIA_NOT_READY");
        variantId = existing.id;
      }
      this.database.prepare(`
        INSERT INTO posts
          (id, user_id, video_id, title, content, category, status, visibility, location, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, 'published', ?, ?, ?, ?)
      `).run(id, input.userId, input.videoId ?? null, input.title, input.content, input.category,
        input.visibility ?? "public", input.location ?? null, createdAt, createdAt);
      if (input.videoId) {
        this.database.prepare(`
          INSERT INTO post_media (id, post_id, video_id, media_variant_id, sort_order, created_at)
          VALUES (?, ?, ?, ?, 0, ?)
        `).run(randomUUID(), id, input.videoId, variantId, createdAt);
      }
      for (const media of imageMedia) {
        this.database.prepare(`
          INSERT INTO post_media (id, post_id, user_file_id, sort_order, aspect_ratio, created_at)
          VALUES (?, ?, ?, ?, ?, ?)
        `).run(randomUUID(), id, media.mediaAssetId, media.sortOrder, media.aspectRatio, createdAt);
      }
      for (const displayName of normalizeTopics(input.topics ?? [])) {
        const slug = topicSlug(displayName);
        const existing = this.database.prepare("SELECT id FROM topics WHERE slug = ? COLLATE NOCASE")
          .get(slug) as { id: string } | undefined;
        const topicId = existing?.id ?? randomUUID();
        if (!existing) {
          this.database.prepare("INSERT INTO topics (id, slug, display_name, created_at) VALUES (?, ?, ?, ?)")
            .run(topicId, slug, displayName, createdAt);
        }
        this.database.prepare("INSERT OR IGNORE INTO post_topics (post_id, topic_id) VALUES (?, ?)").run(id, topicId);
      }
      this.database.prepare("COMMIT").run();
    } catch (error) {
      this.database.prepare("ROLLBACK").run();
      throw error;
    }
    return this.postById(id, input.userId)!;
  }

  feed(userId: string) {
    const rows = this.database.prepare(postSelect(`
      WHERE posts.status = 'published' AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL
        AND posts.visibility = 'public'
        AND NOT EXISTS (SELECT 1 FROM hidden_posts WHERE hidden_posts.user_id = ? AND hidden_posts.post_id = posts.id)
        AND NOT EXISTS (SELECT 1 FROM user_blocks WHERE user_blocks.blocker_id = ? AND user_blocks.blocked_id = posts.user_id)
        AND (posts.video_id IS NULL OR EXISTS (
          SELECT 1 FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
          WHERE post_media.post_id = posts.id AND media_variants.variant = 'community_playback'
            AND media_variants.status = 'ready' AND media_variants.storage_path IS NOT NULL
            AND media_variants.storage_path <> ''
        ))
      ORDER BY posts.created_at DESC
    `)).all(userId, userId, userId, userId, userId) as unknown as PostRow[];
    return rows.map(postDTO);
  }

  nearbyFeed(userId: string, city?: string) {
    const normalizedCity = city?.trim().toLocaleLowerCase();
    return this.feed(userId).filter((post) => {
      const location = typeof post.location === "string" ? post.location.trim().toLocaleLowerCase() : "";
      return location.length > 0 && (!normalizedCity || location.includes(normalizedCity));
    });
  }

  postDetail(postId: string, userId: string) {
    const post = this.postById(postId, userId);
    if (!post) {
      return undefined;
    }
    const comments = this.database.prepare(`
      SELECT comments.id, comments.post_id, users.nickname AS author, comments.content, comments.created_at
      FROM comments JOIN users ON users.id = comments.user_id
      WHERE comments.post_id = ? ORDER BY comments.created_at ASC
    `).all(postId) as unknown as CommentRow[];
    return {
      post,
      comments: comments.map(commentDTO)
    };
  }

  toggleLike(postId: string, userId: string) {
    if (!this.postById(postId, userId)) {
      return undefined;
    }
    const existing = this.database.prepare("SELECT post_id FROM post_likes WHERE post_id = ? AND user_id = ?")
      .get(postId, userId);
    if (existing) {
      this.database.prepare("DELETE FROM post_likes WHERE post_id = ? AND user_id = ?").run(postId, userId);
    } else {
      this.database.prepare("INSERT INTO post_likes (post_id, user_id, created_at) VALUES (?, ?, ?)")
        .run(postId, userId, new Date().toISOString());
    }
    return this.postById(postId, userId);
  }

  toggleFavorite(postId: string, userId: string) {
    if (!this.postById(postId, userId)) {
      return undefined;
    }
    const existing = this.database.prepare("SELECT post_id FROM post_favorites WHERE post_id = ? AND user_id = ?")
      .get(postId, userId);
    if (existing) {
      this.database.prepare("DELETE FROM post_favorites WHERE post_id = ? AND user_id = ?").run(postId, userId);
    } else {
      this.database.prepare("INSERT INTO post_favorites (post_id, user_id, created_at) VALUES (?, ?, ?)")
        .run(postId, userId, new Date().toISOString());
    }
    return this.postById(postId, userId);
  }

  addComment(postId: string, userId: string, content: string) {
    if (!this.postById(postId, userId)) {
      return undefined;
    }
    const id = randomUUID();
    const createdAt = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO comments (id, post_id, user_id, content, created_at)
      VALUES (?, ?, ?, ?, ?)
    `).run(id, postId, userId, content, createdAt);
    return this.postDetail(postId, userId);
  }

  searchCommunity(userId: string, query: string) {
    const needle = `%${query.toLowerCase()}%`;
    const posts = this.database.prepare(postSelect(`
      WHERE posts.status = 'published' AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL
        AND posts.visibility = 'public'
        AND (LOWER(posts.title) LIKE ? OR LOWER(posts.content) LIKE ?)
        AND NOT EXISTS (SELECT 1 FROM hidden_posts WHERE hidden_posts.user_id = ? AND hidden_posts.post_id = posts.id)
        AND NOT EXISTS (SELECT 1 FROM user_blocks WHERE user_blocks.blocker_id = ? AND user_blocks.blocked_id = posts.user_id)
        AND (posts.video_id IS NULL OR EXISTS (
          SELECT 1 FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
          WHERE post_media.post_id = posts.id AND media_variants.variant = 'community_playback'
            AND media_variants.status = 'ready' AND media_variants.storage_path IS NOT NULL
            AND media_variants.storage_path <> ''
        ))
      ORDER BY posts.created_at DESC LIMIT 30
    `)).all(userId, userId, userId, needle, needle, userId, userId) as unknown as PostRow[];
    const topics = this.database.prepare(`
      SELECT topics.id, topics.slug, topics.display_name, topics.cover_path, COUNT(DISTINCT posts.id) AS post_count
      FROM topics
      JOIN post_topics ON post_topics.topic_id = topics.id
      JOIN posts ON posts.id = post_topics.post_id
      WHERE posts.status = 'published' AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL
        AND posts.visibility = 'public'
        AND NOT EXISTS (SELECT 1 FROM hidden_posts WHERE hidden_posts.user_id = ? AND hidden_posts.post_id = posts.id)
        AND NOT EXISTS (SELECT 1 FROM user_blocks WHERE user_blocks.blocker_id = ? AND user_blocks.blocked_id = posts.user_id)
        AND (LOWER(topics.display_name) LIKE ? OR LOWER(topics.slug) LIKE ?
          OR LOWER(posts.title) LIKE ? OR LOWER(posts.content) LIKE ?)
      GROUP BY topics.id ORDER BY post_count DESC, topics.display_name ASC LIMIT 20
    `).all(userId, userId, needle, needle, needle, needle) as Array<Record<string, unknown>>;
    const users = this.database.prepare(`
      SELECT users.id, users.nickname, profiles.username, profiles.display_name, profiles.avatar_path,
        (SELECT COUNT(*) FROM posts WHERE posts.user_id = users.id AND posts.status = 'published'
          AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL AND posts.visibility = 'public') AS post_count
      FROM users LEFT JOIN profiles ON profiles.user_id = users.id
      WHERE users.status <> 'banned' AND users.id <> ?
        AND (LOWER(users.nickname) LIKE ? OR LOWER(profiles.username) LIKE ? OR LOWER(profiles.display_name) LIKE ?)
        AND NOT EXISTS (SELECT 1 FROM user_blocks WHERE user_blocks.blocker_id = ? AND user_blocks.blocked_id = users.id)
      ORDER BY post_count DESC LIMIT 20
    `).all(userId, needle, needle, needle, userId) as Array<Record<string, unknown>>;
    return {
      posts: posts.map(postDTO),
      topics: topics.map(topicDTO),
      users: users.map((row) => ({
        id: row.id, nickname: row.nickname, username: row.username, displayName: row.display_name,
        avatarPath: row.avatar_path, postCount: Number(row.post_count)
      }))
    };
  }

  listTopics() {
    const rows = this.database.prepare(`
      SELECT topics.id, topics.slug, topics.display_name, topics.cover_path, COUNT(post_topics.post_id) AS post_count
      FROM topics
      JOIN post_topics ON post_topics.topic_id = topics.id
      JOIN posts ON posts.id = post_topics.post_id
      WHERE posts.status = 'published' AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL
        AND posts.visibility = 'public'
      GROUP BY topics.id ORDER BY post_count DESC, topics.display_name ASC LIMIT 50
    `).all() as Array<Record<string, unknown>>;
    return rows.map(topicDTO);
  }

  recordCommunityEvents(userId: string, events: Array<{
    eventId: string; postId?: string; type: string; timestamp: string; context?: Record<string, unknown>;
  }>) {
    const insert = this.database.prepare(`
      INSERT OR IGNORE INTO community_events
        (event_id, post_id, user_id, event_type, occurred_at, context_json, received_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)
    `);
    const receivedAt = new Date().toISOString();
    let accepted = 0;
    for (const event of events) {
      const result = insert.run(event.eventId, event.postId ?? null, userId, event.type, event.timestamp,
        JSON.stringify(event.context ?? {}), receivedAt);
      accepted += Number(result.changes);
    }
    return { accepted, duplicates: events.length - accepted };
  }

  creatorAnalytics(postId: string, userId: string) {
    const owner = this.database.prepare(`
      SELECT id FROM posts WHERE id = ? AND user_id = ? AND deleted_at IS NULL
    `).get(postId, userId);
    if (!owner) return undefined;
    const interactions = this.database.prepare(`
      SELECT
        (SELECT COUNT(*) FROM post_likes WHERE post_id = ?) AS likes,
        (SELECT COUNT(*) FROM comments WHERE post_id = ?) AS comments,
        (SELECT COUNT(*) FROM post_favorites WHERE post_id = ?) AS collections,
        (SELECT COUNT(DISTINCT user_id) FROM community_events WHERE post_id = ? AND event_type = 'postOpen') AS views,
        (SELECT COUNT(*) FROM community_events WHERE post_id = ? AND event_type = 'videoStart') AS video_starts,
        (SELECT COUNT(*) FROM community_events WHERE post_id = ? AND event_type = 'videoComplete') AS video_completes
    `).get(postId, postId, postId, postId, postId, postId) as Record<string, number>;
    const starts = Number(interactions.video_starts);
    const completes = Number(interactions.video_completes);
    return {
      postId,
      views: Number(interactions.views),
      likes: Number(interactions.likes),
      comments: Number(interactions.comments),
      collections: Number(interactions.collections),
      completionRate: starts >= 5 ? Math.min(1, completes / starts) : null,
      completionSampleSize: starts,
      completionRateReliable: starts >= 5
    };
  }

  reportPost(userId: string, postId: string, reason: string, detail: string) {
    if (!this.postById(postId, userId)) return undefined;
    const id = randomUUID();
    this.database.prepare(`
      INSERT OR IGNORE INTO community_reports (id, reporter_id, post_id, reason, detail, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
    `).run(id, userId, postId, reason, detail, new Date().toISOString());
    return { id, postId, reason, status: "pending" };
  }

  hidePost(userId: string, postId: string) {
    if (!this.postById(postId, userId)) return false;
    this.database.prepare("INSERT OR IGNORE INTO hidden_posts (user_id, post_id, created_at) VALUES (?, ?, ?)")
      .run(userId, postId, new Date().toISOString());
    return true;
  }

  blockUser(userId: string, blockedId: string) {
    if (userId === blockedId || !this.findUserById(blockedId)) return false;
    this.database.prepare("INSERT OR IGNORE INTO user_blocks (blocker_id, blocked_id, created_at) VALUES (?, ?, ?)")
      .run(userId, blockedId, new Date().toISOString());
    return true;
  }

  communityUsers(userId: string) {
    const rows = this.database.prepare(`
      SELECT users.id, users.nickname, users.created_at,
        (SELECT COUNT(*) FROM posts WHERE posts.user_id = users.id AND posts.status = 'published'
          AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL AND posts.visibility = 'public') AS post_count,
        EXISTS(
          SELECT 1 FROM user_follows
          WHERE user_follows.follower_id = ?
            AND user_follows.following_id = users.id
        ) AS is_following
      FROM users
      WHERE users.id <> ? AND users.status <> 'banned'
      ORDER BY is_following DESC, post_count DESC, users.created_at DESC
      LIMIT 40
    `).all(userId, userId) as unknown as CommunityUserRow[];
    return rows.map(communityUserDTO);
  }

  followingFeed(userId: string) {
    const rows = this.database.prepare(postSelect(`
      WHERE EXISTS(
        SELECT 1 FROM user_follows
        WHERE user_follows.follower_id = ?
          AND user_follows.following_id = posts.user_id
      )
      AND posts.status = 'published' AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL
      AND posts.visibility = 'public'
      AND NOT EXISTS (SELECT 1 FROM hidden_posts WHERE hidden_posts.user_id = ? AND hidden_posts.post_id = posts.id)
      AND NOT EXISTS (SELECT 1 FROM user_blocks WHERE user_blocks.blocker_id = ? AND user_blocks.blocked_id = posts.user_id)
      AND (posts.video_id IS NULL OR EXISTS (
        SELECT 1 FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
        WHERE post_media.post_id = posts.id AND media_variants.variant = 'community_playback'
          AND media_variants.status = 'ready' AND media_variants.storage_path IS NOT NULL
          AND media_variants.storage_path <> ''
      ))
      ORDER BY posts.created_at DESC
    `)).all(userId, userId, userId, userId, userId, userId) as unknown as PostRow[];
    return rows.map(postDTO);
  }

  toggleFollow(targetUserId: string, currentUserId: string) {
    if (targetUserId === currentUserId) {
      return undefined;
    }
    const target = this.findUserById(targetUserId);
    if (!target || target.status === "banned") {
      return undefined;
    }
    const existing = this.database.prepare(`
      SELECT following_id FROM user_follows
      WHERE follower_id = ? AND following_id = ?
    `).get(currentUserId, targetUserId);
    if (existing) {
      this.database.prepare(`
        DELETE FROM user_follows WHERE follower_id = ? AND following_id = ?
      `).run(currentUserId, targetUserId);
    } else {
      this.database.prepare(`
        INSERT INTO user_follows (follower_id, following_id, created_at)
        VALUES (?, ?, ?)
      `).run(currentUserId, targetUserId, new Date().toISOString());
    }
    return this.communityUser(targetUserId, currentUserId);
  }

  private videoById(id: string) {
    const row = this.database.prepare(`
      SELECT id, title, court_name, duration_seconds, status, created_at, size_bytes
      FROM videos WHERE id = ?
    `).get(id.toLowerCase()) as VideoRow | undefined;
    return row ? videoDTO(row) : undefined;
  }

  private postById(id: string, userId: string) {
    const row = this.database.prepare(postSelect(`
      WHERE posts.id = ? AND posts.status = 'published'
        AND posts.moderation_state IN ('visible', 'limited') AND posts.deleted_at IS NULL
        AND (posts.visibility IN ('public', 'unlisted') OR posts.user_id = ?)
        AND NOT EXISTS (SELECT 1 FROM hidden_posts WHERE hidden_posts.user_id = ? AND hidden_posts.post_id = posts.id)
        AND NOT EXISTS (SELECT 1 FROM user_blocks WHERE user_blocks.blocker_id = ? AND user_blocks.blocked_id = posts.user_id)
    `)).get(userId, userId, userId, id, userId, userId, userId) as PostRow | undefined;
    return row ? postDTO(row) : undefined;
  }

  private communityUser(targetUserId: string, currentUserId: string) {
    const row = this.database.prepare(`
      SELECT users.id, users.nickname, users.created_at,
        (SELECT COUNT(*) FROM posts WHERE posts.user_id = users.id AND posts.status = 'published'
          AND posts.moderation_state = 'visible' AND posts.deleted_at IS NULL AND posts.visibility = 'public') AS post_count,
        EXISTS(
          SELECT 1 FROM user_follows
          WHERE user_follows.follower_id = ?
            AND user_follows.following_id = users.id
        ) AS is_following
      FROM users WHERE users.id = ? AND users.status <> 'banned'
    `).get(currentUserId, targetUserId) as CommunityUserRow | undefined;
    return row ? communityUserDTO(row) : undefined;
  }

  adminListResource(slug: string): { rows: Record<string, unknown>[] } | undefined {
    switch (slug) {
      case "users":
        return { rows: this.adminUsers() };
      case "content":
        return { rows: this.adminContent() };
      case "arena-posts":
        return { rows: this.adminArenaPosts() };
      case "reports":
      case "matches":
      case "membership":
      case "datasets":
      case "annotation":
      case "training":
      case "models":
      case "courts":
      case "content-review":
      case "report-handling":
      case "system-settings":
      case "release-check":
        return { rows: this.adminGenericResource(slug) };
      case "recordings":
        return { rows: this.adminRecordings() };
      case "highlights":
        return { rows: this.adminHighlights() };
      case "storage":
        return { rows: this.adminStorage() };
      case "ai-tasks":
        return { rows: this.adminAIJobs() };
      case "venues":
        return { rows: this.adminVenues() };
      case "devices":
        return { rows: this.adminDevices() };
      default:
        return undefined;
    }
  }

  adminPatchResource(slug: string, id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    switch (slug) {
      case "users":
        return this.adminPatchUser(id, patch);
      case "content":
        return this.adminPatchPost(id, patch);
      case "arena-posts":
        return this.adminPatchArenaPost(id, patch);
      case "reports":
      case "matches":
      case "membership":
      case "datasets":
      case "annotation":
      case "training":
      case "models":
      case "courts":
      case "content-review":
      case "report-handling":
      case "system-settings":
      case "release-check":
        return this.adminPatchGenericResource(slug, id, patch);
      case "recordings":
        return this.adminPatchRecording(id, patch);
      case "highlights":
        return this.adminPatchHighlight(id, patch);
      case "storage":
        return this.adminPatchStorage(id, patch);
      case "ai-tasks":
        return this.adminPatchAIJob(id, patch);
      case "venues":
        return this.adminPatchVenue(id, patch);
      case "devices":
        return this.adminPatchDevice(id, patch);
      default:
        return undefined;
    }
  }

  // ── Release Check 单项:真实持久化(复用 admin_resource_rows)+ 审计历史 ──────
  listReleaseCheckItems(): Record<string, unknown>[] {
    return this.adminGenericResource("release-check");
  }

  getReleaseCheckItem(id: string): Record<string, unknown> | undefined {
    return this.listReleaseCheckItems().find((r) => String(r.id) === id);
  }

  // 更新单项状态/证据并追加审计历史。归档不存在则 undefined。
  patchReleaseCheckItem(
    id: string,
    patch: { status?: string; severity?: string; owner?: string; evidence?: string; notes?: string },
    updatedBy: string
  ): Record<string, unknown> | undefined {
    const updatedAt = new Date().toISOString();
    const merged: Record<string, unknown> = { ...patch, updated_by: updatedBy, updated_at: updatedAt };
    // severity 在通用资源里以 priority 字段展示,保持兼容。
    if (patch.severity !== undefined) merged.priority = patch.severity;
    const row = this.adminPatchGenericResource("release-check", id, merged);
    if (!row) return undefined;
    this.database.prepare(
      `INSERT INTO release_check_history (id, item_id, status, severity, owner, evidence, notes, updated_by, created_at)
       VALUES (?,?,?,?,?,?,?,?,?)`
    ).run(
      randomUUID(), id,
      String(row.status ?? ""), String(row.priority ?? row.severity ?? ""),
      String(row.owner ?? ""), String(row.evidence ?? ""), String(row.notes ?? ""),
      updatedBy, updatedAt
    );
    return row;
  }

  listReleaseCheckHistory(itemId: string, limit = 200): ReleaseCheckHistoryRow[] {
    return this.database.prepare(
      "SELECT * FROM release_check_history WHERE item_id = ? ORDER BY created_at DESC, id DESC LIMIT ?"
    ).all(itemId, limit) as ReleaseCheckHistoryRow[];
  }

  listAIProviders(): AIProviderDTO[] {
    this.ensureAIProviderSeeds();
    const rows = this.database.prepare(
      "SELECT * FROM ai_providers ORDER BY is_default DESC, fallback_priority ASC, custom ASC, provider_name ASC"
    ).all() as AIProviderRow[];
    return rows.map(aiProviderDTO);
  }

  getAIProvider(providerId: string): AIProviderDTO | undefined {
    this.ensureAIProviderSeeds();
    const row = this.database.prepare("SELECT * FROM ai_providers WHERE provider_id = ?")
      .get(providerId) as AIProviderRow | undefined;
    return row ? aiProviderDTO(row) : undefined;
  }

  createAIProvider(input: AIProviderConfigInput, actor = "admin-api"): AIProviderDTO {
    const now = new Date().toISOString();
    const secret = secretMetadata(input.providerId, input.apiKey);
    if (input.isDefault) {
      this.database.prepare("UPDATE ai_providers SET is_default = 0").run();
    }
    this.database.prepare(`
      INSERT INTO ai_providers (
        provider_id, provider_name, type, base_url, api_key_masked, api_key_ref,
        default_model, fallback_model, fallback_priority, available_models_json, temperature, max_tokens,
        supports_tool_calling, supports_vision, supports_file_upload, supports_json_mode,
        enabled, is_default, custom, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      input.providerId,
      input.providerName,
      input.type,
      input.baseUrl ?? "",
      secret.masked,
      secret.ref,
      input.defaultModel ?? "",
      input.fallbackModel ?? "",
      input.fallbackPriority ?? 100,
      JSON.stringify(input.availableModels ?? []),
      input.temperature ?? 0.2,
      input.maxTokens ?? 4096,
      input.supportsToolCalling ? 1 : 0,
      input.supportsVision ? 1 : 0,
      input.supportsFileUpload ? 1 : 0,
      input.supportsJsonMode ? 1 : 0,
      input.enabled === false ? 0 : 1,
      input.isDefault ? 1 : 0,
      input.custom === false ? 0 : 1,
      now,
      now
    );
    this.recordAIProviderAudit({
      actor,
      action: "create",
      providerId: input.providerId,
      providerName: input.providerName,
      changedFields: Object.keys(input).filter((key) => key !== "apiKey"),
      result: "success",
      detail: secret.storage === "local_encrypted"
        ? "api key encrypted with local server secret store"
        : secret.ref
          ? "api key accepted as masked metadata; usable secret storage pending KMS"
          : "provider metadata created"
    });
    return this.getAIProvider(input.providerId)!;
  }

  patchAIProvider(providerId: string, patch: AIProviderConfigPatch, actor = "admin-api"): AIProviderDTO | undefined {
    const existing = this.database.prepare("SELECT * FROM ai_providers WHERE provider_id = ?")
      .get(providerId) as AIProviderRow | undefined;
    if (!existing) return undefined;
    const now = new Date().toISOString();
    const secret = "apiKey" in patch ? secretMetadata(providerId, patch.apiKey) : undefined;
    const isDefault = patch.isDefault ?? (existing.is_default === 1);
    if (isDefault) {
      this.database.prepare("UPDATE ai_providers SET is_default = 0").run();
    }
    this.database.prepare(`
      UPDATE ai_providers
      SET provider_name = ?, type = ?, base_url = ?, api_key_masked = ?, api_key_ref = ?,
          default_model = ?, fallback_model = ?, fallback_priority = ?, available_models_json = ?,
          temperature = ?, max_tokens = ?, supports_tool_calling = ?, supports_vision = ?,
          supports_file_upload = ?, supports_json_mode = ?, enabled = ?, is_default = ?,
          updated_at = ?
      WHERE provider_id = ?
    `).run(
      patch.providerName ?? existing.provider_name,
      patch.type ?? existing.type,
      patch.baseUrl ?? existing.base_url,
      secret ? secret.masked : existing.api_key_masked,
      secret ? secret.ref : existing.api_key_ref,
      patch.defaultModel ?? existing.default_model,
      patch.fallbackModel ?? existing.fallback_model,
      patch.fallbackPriority ?? existing.fallback_priority,
      patch.availableModels ? JSON.stringify(patch.availableModels) : existing.available_models_json,
      patch.temperature ?? existing.temperature,
      patch.maxTokens ?? existing.max_tokens,
      patch.supportsToolCalling === undefined ? existing.supports_tool_calling : patch.supportsToolCalling ? 1 : 0,
      patch.supportsVision === undefined ? existing.supports_vision : patch.supportsVision ? 1 : 0,
      patch.supportsFileUpload === undefined ? existing.supports_file_upload : patch.supportsFileUpload ? 1 : 0,
      patch.supportsJsonMode === undefined ? existing.supports_json_mode : patch.supportsJsonMode ? 1 : 0,
      patch.enabled === undefined ? existing.enabled : patch.enabled ? 1 : 0,
      isDefault ? 1 : 0,
      now,
      providerId
    );
    if (secret || patch.baseUrl !== undefined) {
      this.database.prepare(`
        UPDATE ai_providers
        SET last_test_status = '', last_tested_at = '', last_test_latency_ms = NULL,
            last_test_model_count = 0, last_test_message = ''
        WHERE provider_id = ?
      `).run(providerId);
    }
    this.recordAIProviderAudit({
      actor,
      action: secret ? "key_update" : "update",
      providerId,
      providerName: patch.providerName ?? existing.provider_name,
      changedFields: Object.keys(patch).filter((key) => key !== "apiKey"),
      result: "success",
      detail: secret
        ? secret.storage === "local_encrypted"
          ? "api key rotated through local server secret store"
          : "api key rotated as masked metadata; usable secret storage pending KMS"
        : "provider metadata updated"
    });
    return this.getAIProvider(providerId);
  }

  deleteAIProvider(providerId: string, actor = "admin-api"): "deleted" | "protected" | "not_found" {
    const existing = this.database.prepare("SELECT * FROM ai_providers WHERE provider_id = ?")
      .get(providerId) as AIProviderRow | undefined;
    if (!existing) return "not_found";
    if (existing.custom !== 1) {
      this.recordAIProviderAudit({
        actor,
        action: "delete",
        providerId,
        providerName: existing.provider_name,
        changedFields: [],
        result: "blocked",
        detail: "built-in provider cannot be deleted"
      });
      return "protected";
    }
    this.database.prepare("DELETE FROM ai_providers WHERE provider_id = ?").run(providerId);
    this.recordAIProviderAudit({
      actor,
      action: "delete",
      providerId,
      providerName: existing.provider_name,
      changedFields: [],
      result: "success",
      detail: "custom provider deleted"
    });
    return "deleted";
  }

  listAIProviderAuditLogs(limit = 200): AIProviderAuditDTO[] {
    const rows = this.database.prepare(
      "SELECT * FROM ai_provider_audit_logs ORDER BY at DESC, id DESC LIMIT ?"
    ).all(limit) as AIProviderAuditRow[];
    return rows.map(aiProviderAuditDTO);
  }

  getAIProviderSecret(providerId: string): string | undefined {
    this.ensureAIProviderSeeds();
    const row = this.database.prepare("SELECT api_key_ref FROM ai_providers WHERE provider_id = ?")
      .get(providerId) as Pick<AIProviderRow, "api_key_ref"> | undefined;
    return row ? decryptLocalProviderSecret(providerId, row.api_key_ref) : undefined;
  }

  inspectAIProviderSecretRef(providerId: string): string {
    this.ensureAIProviderSeeds();
    const row = this.database.prepare("SELECT api_key_ref FROM ai_providers WHERE provider_id = ?")
      .get(providerId) as Pick<AIProviderRow, "api_key_ref"> | undefined;
    return row?.api_key_ref ?? "";
  }

  recordAIProviderConnectionTest(provider: AIProviderDTO, input: {
    actor: string;
    result: string;
    detail: string;
    status: string;
    latencyMs: number | null;
    modelCount: number;
    message: string;
  }): void {
    this.database.prepare(`
      UPDATE ai_providers
      SET last_test_status = ?, last_tested_at = ?, last_test_latency_ms = ?,
          last_test_model_count = ?, last_test_message = ?
      WHERE provider_id = ?
    `).run(
      input.status,
      new Date().toISOString(),
      input.latencyMs,
      input.modelCount,
      input.message,
      provider.providerId
    );
    this.recordAIProviderAudit({
      actor: input.actor,
      action: "test",
      providerId: provider.providerId,
      providerName: provider.providerName,
      changedFields: [],
      result: input.result,
      detail: input.detail
    });
  }

  recordAIProviderInvocation(provider: AIProviderDTO, input: { actor: string; result: string; detail: string }): void {
    this.recordAIProviderAudit({
      actor: input.actor,
      action: "invoke",
      providerId: provider.providerId,
      providerName: provider.providerName,
      changedFields: [],
      result: input.result,
      detail: input.detail
    });
  }

  cloudCoachCachedResult(cacheKey: string, now = new Date().toISOString()): unknown | undefined {
    const row = this.database.prepare(
      "SELECT result_json FROM cloud_coach_cache WHERE cache_key = ? AND expires_at > ?"
    ).get(cacheKey, now) as { result_json: string } | undefined;
    if (!row) return undefined;
    try { return JSON.parse(row.result_json) as unknown; } catch { return undefined; }
  }

  cacheCloudCoachResult(cacheKey: string, result: unknown, expiresAt: string): void {
    this.database.prepare(`
      INSERT INTO cloud_coach_cache (cache_key, result_json, expires_at, created_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(cache_key) DO UPDATE SET
        result_json = excluded.result_json, expires_at = excluded.expires_at, created_at = excluded.created_at
    `).run(cacheKey, JSON.stringify(result), expiresAt, new Date().toISOString());
  }

  consumeCloudCoachBudget(month: string, costCents: number, capCents: number): boolean {
    if (!Number.isInteger(costCents) || costCents <= 0 || !Number.isInteger(capCents) || capCents < costCents) return false;
    const now = new Date().toISOString();
    const result = this.database.prepare(`
      INSERT INTO cloud_coach_monthly_usage (month, used_cents, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(month) DO UPDATE SET used_cents = used_cents + excluded.used_cents, updated_at = excluded.updated_at
      WHERE cloud_coach_monthly_usage.used_cents + excluded.used_cents <= ?
    `).run(month, costCents, now, capCents);
    return Number(result.changes) === 1;
  }

  cloudCoachBudget(month: string): { usedCents: number; capCents: number } {
    const row = this.database.prepare(
      "SELECT used_cents FROM cloud_coach_monthly_usage WHERE month = ?"
    ).get(month) as { used_cents: number } | undefined;
    return { usedCents: Number(row?.used_cents ?? 0), capCents: 900 };
  }

  consumeCloudCoachAmdBudget(day: string, costPts: number, capPts: number): boolean {
    if (!Number.isInteger(costPts) || costPts <= 0 || !Number.isInteger(capPts) || capPts < costPts) return false;
    const result = this.database.prepare(`
      INSERT INTO cloud_coach_amd_daily_usage (day, used_pts, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(day) DO UPDATE SET used_pts = used_pts + excluded.used_pts, updated_at = excluded.updated_at
      WHERE cloud_coach_amd_daily_usage.used_pts + excluded.used_pts <= ?
    `).run(day, costPts, new Date().toISOString(), capPts);
    return Number(result.changes) === 1;
  }

  cloudCoachAmdBudget(day: string, capPts = 4): { usedPts: number; capPts: number } {
    const row = this.database.prepare(
      "SELECT used_pts FROM cloud_coach_amd_daily_usage WHERE day = ?"
    ).get(day) as { used_pts: number } | undefined;
    return { usedPts: Number(row?.used_pts ?? 0), capPts };
  }

  consumeCloudCoachAdaptionBudget(costCredits: number, capCredits: number): boolean {
    if (!Number.isInteger(costCredits) || costCredits <= 0 || !Number.isInteger(capCredits) || capCredits < costCredits) return false;
    const result = this.database.prepare(`
      INSERT INTO cloud_coach_adaption_usage (id, used_credits, updated_at)
      VALUES (1, ?, ?)
      ON CONFLICT(id) DO UPDATE SET used_credits = used_credits + excluded.used_credits, updated_at = excluded.updated_at
      WHERE cloud_coach_adaption_usage.used_credits + excluded.used_credits <= ?
    `).run(costCredits, new Date().toISOString(), capCredits);
    return Number(result.changes) === 1;
  }

  cloudCoachAdaptionBudget(capCredits = 900): { usedCredits: number; capCredits: number } {
    const row = this.database.prepare(
      "SELECT used_credits FROM cloud_coach_adaption_usage WHERE id = 1"
    ).get() as { used_credits: number } | undefined;
    return { usedCredits: Number(row?.used_credits ?? 0), capCredits };
  }

  createAIJob(input: {
    id?: string;
    userId?: string;
    videoId?: string;
    kind: string;
    status?: "queued" | "processing" | "running" | "completed" | "failed" | "not_ready";
    input: unknown;
    errorMessage?: string;
  }) {
    const id = input.id ?? randomUUID();
    const now = new Date().toISOString();
    const status = input.status ?? "queued";
    this.database.prepare(`
      INSERT INTO ai_jobs (
        id, user_id, video_id, kind, status, input_json, error_message, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      id,
      input.userId ?? null,
      input.videoId ?? null,
      input.kind,
      status,
      JSON.stringify(input.input),
      input.errorMessage ?? null,
      now,
      now
    );
    this.recordAIJobEvent(id, status, input.errorMessage);
    return this.aiJob(id)!;
  }

  markAIJobProcessing(jobId: string) {
    const now = new Date().toISOString();
    this.database.prepare(`
      UPDATE ai_jobs
      SET status = 'processing', error_message = NULL, updated_at = ?
      WHERE id = ? AND status = 'queued'
    `).run(now, jobId);
    if (this.aiJob(jobId)?.status === "processing") {
      this.recordAIJobEvent(jobId, "processing");
    }
    return this.aiJob(jobId)!;
  }

  completeAIJob(jobId: string, result: unknown) {
    const now = new Date().toISOString();
    this.database.prepare(`
      UPDATE ai_jobs
      SET status = 'completed', error_message = NULL, updated_at = ?
      WHERE id = ? AND status IN ('queued', 'processing', 'running')
    `).run(now, jobId);
    const updated = this.aiJob(jobId)!;
    if (updated.status !== "completed") return updated;
    this.database.prepare(`
      INSERT INTO ai_results (id, job_id, result_json, created_at)
      VALUES (?, ?, ?, ?)
    `).run(randomUUID(), jobId, JSON.stringify(result), now);
    this.recordAIJobEvent(jobId, "completed");
    return this.aiJob(jobId)!;
  }

  failAIJob(jobId: string, message: string) {
    const now = new Date().toISOString();
    this.database.prepare(`
      UPDATE ai_jobs
      SET status = 'failed', error_message = ?, updated_at = ?
      WHERE id = ? AND status IN ('queued', 'processing', 'running')
    `).run(message, now, jobId);
    const updated = this.aiJob(jobId)!;
    if (updated.status === "failed") this.recordAIJobEvent(jobId, "failed", message);
    return updated;
  }

  cancelAIJob(jobId: string) {
    const now = new Date().toISOString();
    this.database.prepare(`
      UPDATE ai_jobs
      SET status = 'cancelled', error_message = NULL, updated_at = ?
      WHERE id = ? AND status IN ('queued', 'processing', 'running')
    `).run(now, jobId);
    const updated = this.aiJob(jobId);
    if (updated?.status === "cancelled"
        && !updated.statusHistory.some((event) => event.status === "cancelled")) {
      this.recordAIJobEvent(jobId, "cancelled", "用户请求终止任务");
    }
    return this.aiJob(jobId);
  }

  aiJob(id: string) {
    const row = this.database.prepare(`
      SELECT
        ai_jobs.id,
        ai_jobs.user_id,
        ai_jobs.video_id,
        ai_jobs.kind,
        ai_jobs.status,
        ai_jobs.input_json,
        ai_jobs.error_message,
        ai_jobs.created_at,
        ai_jobs.updated_at,
        ai_results.result_json,
        ai_results.created_at AS result_created_at
      FROM ai_jobs
      LEFT JOIN ai_results ON ai_results.job_id = ai_jobs.id
      WHERE ai_jobs.id = ?
      ORDER BY ai_results.created_at DESC
      LIMIT 1
    `).get(id) as AIJobRow | undefined;
    return row ? aiJobDTO(row, this.aiJobEvents(id)) : undefined;
  }

  aiJobEvents(jobId: string) {
    return this.database.prepare(`
      SELECT id, job_id, status, message, created_at
      FROM ai_job_events
      WHERE job_id = ?
      ORDER BY created_at ASC, rowid ASC
    `).all(jobId) as unknown as AIJobEventRow[];
  }

  createVideoSegment(input: {
    videoId: string;
    jobId: string;
    segmentType: string;
    startSeconds: number;
    durationSeconds: number;
    confidence?: number;
    labels: string[];
  }) {
    const id = randomUUID();
    this.database.prepare(`
      INSERT INTO video_segments (
        id, video_id, job_id, segment_type, start_seconds, duration_seconds,
        confidence, labels_json, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      id,
      input.videoId,
      input.jobId,
      input.segmentType,
      input.startSeconds,
      input.durationSeconds,
      input.confidence ?? null,
      JSON.stringify(input.labels),
      new Date().toISOString()
    );
    return { id, ...input };
  }

  createHighlightClip(input: {
    videoId: string;
    jobId: string;
    title: string;
    durationSeconds: number;
    storageFilename?: string;
    coverFilename?: string;
    status: string;
  }) {
    const id = randomUUID();
    this.database.prepare(`
      INSERT INTO highlight_clips (
        id, video_id, job_id, title, duration_seconds, storage_filename,
        cover_filename, status, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      id,
      input.videoId,
      input.jobId,
      input.title,
      input.durationSeconds,
      input.storageFilename ?? null,
      input.coverFilename ?? null,
      input.status,
      new Date().toISOString()
    );
    return { id, ...input };
  }

  highlightClipFile(id: string): HighlightClipFileRow | undefined {
    return this.database.prepare(`
      SELECT highlight_clips.id, highlight_clips.title, highlight_clips.duration_seconds,
        highlight_clips.storage_filename, highlight_clips.cover_filename, highlight_clips.status,
        videos.user_id AS user_id
      FROM highlight_clips
      LEFT JOIN videos ON videos.id = highlight_clips.video_id
      WHERE highlight_clips.id = ?
    `).get(id) as HighlightClipFileRow | undefined;
  }

  private recordAIJobEvent(jobId: string, status: string, message?: string | null): void {
    this.database.prepare(`
      INSERT INTO ai_job_events (id, job_id, status, message, created_at)
      VALUES (?, ?, ?, ?, ?)
    `).run(randomUUID(), jobId, status, message ?? null, new Date().toISOString());
  }

  upsertDevice(input: {
    id: string;
    name: string;
    type?: string;
    model?: string | null;
    firmwareVersion?: string | null;
    batteryPercent?: number | null;
    temperatureCelsius?: number | null;
    storagePercent?: number | null;
    networkQuality?: string;
    status?: string;
    capabilities?: string[];
  }): void {
    const now = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO devices (
        id, name, type, model, firmware_version, battery_percent, temperature_celsius,
        storage_percent, network_quality, status, capabilities_json, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        type = excluded.type,
        model = excluded.model,
        firmware_version = excluded.firmware_version,
        battery_percent = excluded.battery_percent,
        temperature_celsius = excluded.temperature_celsius,
        storage_percent = excluded.storage_percent,
        network_quality = excluded.network_quality,
        status = excluded.status,
        capabilities_json = excluded.capabilities_json,
        updated_at = excluded.updated_at
    `).run(
      input.id, input.name, input.type ?? "camera", input.model ?? null,
      input.firmwareVersion ?? null, input.batteryPercent ?? null,
      input.temperatureCelsius ?? null, input.storagePercent ?? null,
      input.networkQuality ?? "unknown", input.status ?? "offline",
      JSON.stringify(input.capabilities ?? []), now
    );
  }

  createDevicePairingChallenge(input: { deviceId: string; code: string; expiresAt: string }): string {
    const id = randomUUID();
    this.database.prepare(`
      INSERT INTO device_pairing_challenges (id, device_id, code_hash, expires_at, created_at)
      VALUES (?, ?, ?, ?, ?)
    `).run(id, input.deviceId, pairingCodeHash(input.deviceId, input.code), input.expiresAt, new Date().toISOString());
    return id;
  }

  pairDevice(input: { userId: string; deviceId: string; code: string; nickname?: string }): DevicePairingResult {
    const device = this.database.prepare("SELECT id FROM devices WHERE id = ?").get(input.deviceId);
    if (!device) return { status: "device_not_found" };
    const challenge = this.database.prepare(`
      SELECT id, code_hash, expires_at
      FROM device_pairing_challenges
      WHERE device_id = ? AND consumed_at IS NULL
      ORDER BY created_at DESC LIMIT 1
    `).get(input.deviceId) as { id: string; code_hash: string; expires_at: string } | undefined;
    if (!challenge) return { status: "challenge_missing" };
    if (new Date(challenge.expires_at).getTime() <= Date.now()) return { status: "challenge_expired" };
    if (challenge.code_hash !== pairingCodeHash(input.deviceId, input.code)) return { status: "wrong_code" };

    const now = new Date().toISOString();
    this.database.prepare("UPDATE device_pairing_challenges SET consumed_at = ? WHERE id = ? AND consumed_at IS NULL")
      .run(now, challenge.id);
    const existing = this.database.prepare("SELECT id FROM device_bindings WHERE user_id = ? AND device_id = ?")
      .get(input.userId, input.deviceId) as { id: string } | undefined;
    const bindingId = existing?.id ?? randomUUID();
    this.database.prepare(`
      INSERT INTO device_bindings (id, user_id, device_id, role, paired_at, last_seen_at, status, nickname)
      VALUES (?, ?, ?, 'owner', ?, ?, 'paired', ?)
      ON CONFLICT(user_id, device_id) DO UPDATE SET
        role = 'owner', paired_at = excluded.paired_at, last_seen_at = excluded.last_seen_at,
        status = 'paired', nickname = excluded.nickname
    `).run(bindingId, input.userId, input.deviceId, now, now, input.nickname?.trim() ?? "");
    return { status: "paired", binding: this.deviceBinding(input.userId, bindingId)! };
  }

  listDeviceBindings(userId: string): Record<string, unknown>[] {
    return this.database.prepare(deviceBindingSelect("WHERE device_bindings.user_id = ? ORDER BY device_bindings.paired_at DESC"))
      .all(userId).map(deviceBindingDTO);
  }

  deviceBinding(userId: string, bindingId: string): Record<string, unknown> | undefined {
    const row = this.database.prepare(deviceBindingSelect("WHERE device_bindings.user_id = ? AND device_bindings.id = ?"))
      .get(userId, bindingId) as Record<string, unknown> | undefined;
    return row ? deviceBindingDTO(row) : undefined;
  }

  renameDeviceBinding(userId: string, bindingId: string, nickname: string): Record<string, unknown> | undefined {
    const result = this.database.prepare(`
      UPDATE device_bindings SET nickname = ?
      WHERE id = ? AND user_id = ? AND status <> 'revoked'
    `).run(nickname.trim(), bindingId, userId);
    return Number(result.changes) ? this.deviceBinding(userId, bindingId) : undefined;
  }

  revokeDeviceBinding(userId: string, bindingId: string): Record<string, unknown> | undefined {
    const result = this.database.prepare(`
      UPDATE device_bindings SET status = 'revoked'
      WHERE id = ? AND user_id = ? AND status <> 'revoked'
    `).run(bindingId, userId);
    return Number(result.changes) ? this.deviceBinding(userId, bindingId) : undefined;
  }

  deviceDiagnosticReport(userId: string, bindingId: string): Record<string, unknown> | undefined {
    const row = this.database.prepare(deviceBindingSelect("WHERE device_bindings.user_id = ? AND device_bindings.id = ?"))
      .get(userId, bindingId) as Record<string, unknown> | undefined;
    if (!row) return undefined;
    const lastSeen = row.last_seen_at ? new Date(String(row.last_seen_at)).getTime() : 0;
    const offline = String(row.binding_status) === "offline" || String(row.device_status) === "offline"
      || lastSeen === 0 || Date.now() - lastSeen > 5 * 60_000;
    const checks = [
      { name: "connectivity", status: offline ? "issue" : "ok", detail: offline ? "设备当前离线或上报已过期。" : "最近连接状态正常。" },
      { name: "protocol_compatibility", status: row.protocol_version ? "ok" : "unavailable", detail: row.protocol_version ? `协议 ${String(row.protocol_version)}` : "设备未上报协议版本。" },
      { name: "clock_sync", status: row.clock_offset_ms == null ? "unavailable" : Math.abs(Number(row.clock_offset_ms)) <= 2000 ? "ok" : "issue", detail: row.clock_offset_ms == null ? "设备未上报时钟偏移。" : `时钟偏移 ${Number(row.clock_offset_ms)}ms` },
      { name: "storage", status: row.storage_percent == null ? "unavailable" : Number(row.storage_percent) >= 95 ? "issue" : "ok", detail: row.storage_percent == null ? "设备未上报存储。" : `已使用 ${Number(row.storage_percent)}%` },
      { name: "camera_status", status: row.camera_status == null ? "unavailable" : String(row.camera_status) === "ok" ? "ok" : "issue", detail: row.camera_status == null ? "设备未上报相机状态。" : String(row.camera_status) },
      { name: "firmware", status: row.firmware_version ? "ok" : "unavailable", detail: row.firmware_version ? String(row.firmware_version) : "设备未上报固件版本。" }
    ];
    return {
      bindingId,
      deviceId: row.device_id,
      generatedAt: new Date().toISOString(),
      overallStatus: checks.some((check) => check.status === "issue") ? "issues_found" : "healthy",
      checks
    };
  }

  listFeatureFlags(namespace: string): string[] {
    return (this.database.prepare("SELECT flag FROM feature_flags WHERE namespace = ? AND enabled = 1 ORDER BY flag")
      .all(namespace) as Array<{ flag: string }>).map((row) => row.flag);
  }

  setFeatureFlag(namespace: string, flag: string, enabled: boolean): void {
    this.database.prepare(`
      INSERT INTO feature_flags (namespace, flag, enabled, updated_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(namespace, flag) DO UPDATE SET enabled = excluded.enabled, updated_at = excluded.updated_at
    `).run(namespace, flag, enabled ? 1 : 0, new Date().toISOString());
  }

  recordTelemetryEvent(userId: string, event: {
    eventId: string; schemaVersion: number; name: string; occurredAt: string; environment: string;
    sessionId?: string; resourceId?: string; errorCode?: string; durationMilliseconds?: number;
  }): boolean {
    const result = this.database.prepare(`
      INSERT OR IGNORE INTO telemetry_events
        (event_id, user_id, schema_version, name, occurred_at, environment, session_id, resource_id,
         error_code, duration_milliseconds, received_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(event.eventId, userId, event.schemaVersion, event.name, event.occurredAt, event.environment,
      event.sessionId ?? null, event.resourceId ?? null, event.errorCode ?? null,
      event.durationMilliseconds ?? null, new Date().toISOString());
    return Number(result.changes) === 1;
  }

  listActivityJobs(userId: string): Record<string, unknown>[] {
    return (this.database.prepare(`
      SELECT id, job_type, video_id, status, progress, created_at, started_at, completed_at, error_code
      FROM media_processing_jobs WHERE user_id = ? ORDER BY created_at DESC LIMIT 100
    `).all(userId) as Array<Record<string, unknown>>).map((row) => ({
      id: row.id, type: row.job_type, resourceId: row.video_id, status: row.status,
      progress: Number(row.progress ?? 0), createdAt: row.created_at, startedAt: row.started_at,
      completedAt: row.completed_at, errorCode: row.error_code
    }));
  }

  schemaVersion(): number {
    const row = this.database.prepare("SELECT COALESCE(MAX(version), 0) AS version FROM schema_migrations").get() as { version: number };
    return Number(row.version);
  }

  failMediaProcessingJob(userId: string, jobId: string, errorCode: string): boolean {
    const result = this.database.prepare(`
      UPDATE media_processing_jobs SET status = 'failed', error_code = ?, updated_at = ?
      WHERE id = ? AND user_id = ? AND status IN ('queued', 'running')
    `).run(errorCode, new Date().toISOString(), jobId, userId);
    return Number(result.changes) === 1;
  }

  retryMediaProcessingJob(userId: string, jobId: string): boolean {
    const result = this.database.prepare(`
      UPDATE media_processing_jobs
      SET status = 'queued', stage = 'validate', progress = 0, retry_count = retry_count + 1,
          error_code = NULL, started_at = NULL, completed_at = NULL, updated_at = ?
      WHERE id = ? AND user_id = ? AND status = 'failed'
    `).run(new Date().toISOString(), jobId, userId);
    return Number(result.changes) === 1;
  }

  enqueueMediaPipeline(input: { userId: string; videoId: string; sourceAssetId?: string }): void {
    const now = new Date().toISOString();
    const originalId = randomUUID();
    const communityId = randomUUID();
    this.database.prepare(`
      INSERT OR IGNORE INTO media_variants
        (id, user_id, video_id, source_asset_id, variant, status, created_at, updated_at)
      VALUES (?, ?, ?, ?, 'original', 'ready', ?, ?)
    `).run(originalId, input.userId, input.videoId, input.sourceAssetId ?? null, now, now);
    this.database.prepare(`
      INSERT OR IGNORE INTO media_variants
        (id, user_id, video_id, source_asset_id, variant, status, created_at, updated_at)
      VALUES (?, ?, ?, ?, 'community_playback', 'queued', ?, ?)
    `).run(communityId, input.userId, input.videoId, input.sourceAssetId ?? null, now, now);
    const variant = this.database.prepare(`
      SELECT id FROM media_variants WHERE user_id = ? AND video_id = ? AND variant = 'community_playback'
    `).get(input.userId, input.videoId) as { id: string };
    this.database.prepare(`
      INSERT OR IGNORE INTO media_processing_jobs
        (id, user_id, video_id, variant_id, stage, status, idempotency_key, job_type,
         processor_version, progress, retry_count, created_at, updated_at)
      VALUES (?, ?, ?, ?, 'validate', 'queued', ?, 'community_transcode', 'unassigned', 0, 0, ?, ?)
    `).run(randomUUID(), input.userId, input.videoId, variant.id, `media-pipeline:${input.videoId}:v1`, now, now);
  }

  claimNextMediaProcessingJob(processorVersion: string): ClaimedMediaProcessingJob | undefined {
    this.database.prepare("BEGIN IMMEDIATE").run();
    try {
      const row = this.database.prepare(`
        SELECT jobs.id AS job_id, jobs.user_id, jobs.video_id, jobs.variant_id, jobs.idempotency_key,
          videos.storage_filename, videos.mime_type
        FROM media_processing_jobs AS jobs
        JOIN videos ON videos.id = jobs.video_id AND videos.user_id = jobs.user_id
        WHERE jobs.status = 'queued' AND jobs.job_type = 'community_transcode'
        ORDER BY jobs.created_at ASC
        LIMIT 1
      `).get() as {
        job_id: string; user_id: string; video_id: string; variant_id: string;
        idempotency_key: string; storage_filename: string; mime_type: string;
      } | undefined;
      if (!row) {
        this.database.prepare("COMMIT").run();
        return undefined;
      }
      const now = new Date().toISOString();
      const claimed = this.database.prepare(`
        UPDATE media_processing_jobs
        SET status = 'running', stage = 'validate', processor_version = ?, progress = 0.02,
            started_at = COALESCE(started_at, ?), error_code = NULL, updated_at = ?
        WHERE id = ? AND status = 'queued'
      `).run(processorVersion, now, now, row.job_id);
      if (Number(claimed.changes) !== 1) {
        this.database.prepare("ROLLBACK").run();
        return undefined;
      }
      this.database.prepare("UPDATE media_variants SET status = 'processing', updated_at = ? WHERE id = ?")
        .run(now, row.variant_id);
      this.database.prepare("COMMIT").run();
      return {
        jobId: row.job_id,
        userId: row.user_id,
        videoId: row.video_id,
        variantId: row.variant_id,
        idempotencyKey: row.idempotency_key,
        sourceStorageFilename: row.storage_filename,
        sourceMimeType: row.mime_type,
        processorVersion
      };
    } catch (error) {
      try { this.database.prepare("ROLLBACK").run(); } catch { /* transaction already closed */ }
      throw error;
    }
  }

  updateMediaProcessingProgress(
    jobId: string,
    stage: "validate" | "transcode" | "thumbnail" | "poster" | "playback_rendition" | "ready",
    progress: number
  ): boolean {
    const result = this.database.prepare(`
      UPDATE media_processing_jobs SET stage = ?, progress = ?, updated_at = ?
      WHERE id = ? AND status = 'running'
    `).run(stage, Math.min(0.99, Math.max(0, progress)), new Date().toISOString(), jobId);
    return Number(result.changes) === 1;
  }

  completeMediaProcessingJob(input: {
    jobId: string;
    userId: string;
    videoId: string;
    variantId: string;
    processorVersion: string;
    hlsManifestPath: string;
    hlsSizeBytes: number;
    hlsChecksumSHA256: string;
    proxyPath: string;
    proxySizeBytes: number;
    proxyChecksumSHA256: string;
    thumbnailPath: string;
    thumbnailSizeBytes: number;
    thumbnailChecksumSHA256: string;
    posterPath: string;
    posterSizeBytes: number;
    posterChecksumSHA256: string;
    durationSeconds: number;
  }): boolean {
    const now = new Date().toISOString();
    this.database.prepare("BEGIN IMMEDIATE").run();
    try {
      const rendition = this.database.prepare(`
        UPDATE media_variants
        SET status = 'ready', storage_path = ?, mime_type = 'application/vnd.apple.mpegurl',
            container = 'm3u8', size_bytes = ?, checksum_sha256 = ?, duration_seconds = ?, updated_at = ?
        WHERE id = ? AND user_id = ? AND video_id = ? AND variant = 'community_playback'
      `).run(input.hlsManifestPath, input.hlsSizeBytes, input.hlsChecksumSHA256,
        input.durationSeconds, now, input.variantId, input.userId, input.videoId);
      if (Number(rendition.changes) !== 1) {
        this.database.prepare("ROLLBACK").run();
        return false;
      }
      this.database.prepare(`
        INSERT INTO media_variants
          (id, user_id, video_id, variant, status, storage_path, mime_type, container,
           size_bytes, checksum_sha256, duration_seconds, created_at, updated_at)
        VALUES (?, ?, ?, 'proxy', 'ready', ?, 'video/mp4', 'mp4', ?, ?, ?, ?, ?)
        ON CONFLICT(user_id, video_id, variant) DO UPDATE SET
          status = 'ready', storage_path = excluded.storage_path, mime_type = excluded.mime_type,
          container = excluded.container, size_bytes = excluded.size_bytes,
          checksum_sha256 = excluded.checksum_sha256, duration_seconds = excluded.duration_seconds,
          updated_at = excluded.updated_at
      `).run(randomUUID(), input.userId, input.videoId, input.proxyPath, input.proxySizeBytes,
        input.proxyChecksumSHA256, input.durationSeconds, now, now);
      for (const image of [
        {
          variant: "thumbnail",
          path: input.thumbnailPath,
          sizeBytes: input.thumbnailSizeBytes,
          checksum: input.thumbnailChecksumSHA256
        },
        {
          variant: "poster",
          path: input.posterPath,
          sizeBytes: input.posterSizeBytes,
          checksum: input.posterChecksumSHA256
        }
      ]) {
        this.database.prepare(`
          INSERT INTO media_variants
            (id, user_id, video_id, variant, status, storage_path, mime_type, container,
             size_bytes, checksum_sha256, duration_seconds, created_at, updated_at)
          VALUES (?, ?, ?, ?, 'ready', ?, 'image/jpeg', 'jpeg', ?, ?, ?, ?, ?)
          ON CONFLICT(user_id, video_id, variant) DO UPDATE SET
            status = 'ready', storage_path = excluded.storage_path, mime_type = excluded.mime_type,
            container = excluded.container, size_bytes = excluded.size_bytes,
            checksum_sha256 = excluded.checksum_sha256, duration_seconds = excluded.duration_seconds,
            updated_at = excluded.updated_at
        `).run(randomUUID(), input.userId, input.videoId, image.variant, image.path, image.sizeBytes,
          image.checksum, input.durationSeconds, now, now);
      }
      const job = this.database.prepare(`
        UPDATE media_processing_jobs
        SET status = 'completed', stage = 'ready', processor_version = ?, progress = 1,
            completed_at = ?, error_code = NULL, updated_at = ?
        WHERE id = ? AND user_id = ? AND video_id = ? AND status = 'running'
      `).run(input.processorVersion, now, now, input.jobId, input.userId, input.videoId);
      if (Number(job.changes) !== 1) {
        this.database.prepare("ROLLBACK").run();
        return false;
      }
      this.database.prepare("COMMIT").run();
      return true;
    } catch (error) {
      try { this.database.prepare("ROLLBACK").run(); } catch { /* transaction already closed */ }
      throw error;
    }
  }

  failClaimedMediaProcessingJob(jobId: string, errorCode: string): boolean {
    const now = new Date().toISOString();
    const job = this.database.prepare(`
      UPDATE media_processing_jobs
      SET status = 'failed', error_code = ?, updated_at = ?
      WHERE id = ? AND status = 'running'
      RETURNING variant_id
    `).get(errorCode, now, jobId) as { variant_id: string | null } | undefined;
    if (!job) return false;
    if (job.variant_id) {
      this.database.prepare("UPDATE media_variants SET status = 'failed', updated_at = ? WHERE id = ?")
        .run(now, job.variant_id);
    }
    return true;
  }

  communityRenditionFiles(videoId: string): CommunityRenditionFiles {
    const rows = this.database.prepare(`
      SELECT variant, status, storage_path FROM media_variants
      WHERE video_id = ? AND variant IN ('community_playback', 'proxy')
    `).all(videoId) as Array<{ variant: string; status: string; storage_path: string | null }>;
    const hls = rows.find((row) => row.variant === "community_playback" && row.status === "ready");
    const proxy = rows.find((row) => row.variant === "proxy" && row.status === "ready");
    return { hlsManifestPath: hls?.storage_path ?? null, proxyPath: proxy?.storage_path ?? null };
  }

  completeCommunityRendition(
    userId: string,
    videoId: string,
    processorVersion: string,
    files: { hlsManifestPath: string; proxyPath: string }
  ): boolean {
    const now = new Date().toISOString();
    const variant = this.database.prepare(`
      UPDATE media_variants
      SET status = 'ready', storage_path = ?, mime_type = 'application/vnd.apple.mpegurl',
          container = 'm3u8', updated_at = ?
      WHERE user_id = ? AND video_id = ? AND variant = 'community_playback'
    `).run(files.hlsManifestPath, now, userId, videoId);
    if (Number(variant.changes) === 0) return false;
    this.database.prepare(`
      INSERT INTO media_variants
        (id, user_id, video_id, variant, status, storage_path, mime_type, container, created_at, updated_at)
      VALUES (?, ?, ?, 'proxy', 'ready', ?, 'video/mp4', 'mp4', ?, ?)
      ON CONFLICT(user_id, video_id, variant) DO UPDATE SET
        status = 'ready', storage_path = excluded.storage_path, mime_type = excluded.mime_type,
        container = excluded.container, updated_at = excluded.updated_at
    `).run(randomUUID(), userId, videoId, files.proxyPath, now, now);
    this.database.prepare(`
      UPDATE media_processing_jobs
      SET status = 'completed', stage = 'ready', processor_version = ?, progress = 1,
          completed_at = ?, updated_at = ?
      WHERE user_id = ? AND video_id = ? AND status <> 'completed'
    `).run(processorVersion, now, now, userId, videoId);
    return true;
  }

  sportProfile(userId: string): Record<string, unknown> {
    const now = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO user_sport_profiles (user_id, primary_sport, updated_at)
      VALUES (?, 'badminton', ?) ON CONFLICT(user_id) DO NOTHING
    `).run(userId, now);
    const row = this.database.prepare("SELECT * FROM user_sport_profiles WHERE user_id = ?").get(userId) as Record<string, unknown>;
    return sportProfileDTO(row);
  }

  updateSportProfile(userId: string, patch: {
    primarySport?: string;
    preferredHand?: string | null;
    skillLevel?: string | null;
    homeCity?: string | null;
    trainingGoal?: string | null;
  }): Record<string, unknown> {
    const current = this.sportProfile(userId) as any;
    const updatedAt = new Date().toISOString();
    this.database.prepare(`
      UPDATE user_sport_profiles SET primary_sport = ?, preferred_hand = ?, skill_level = ?,
        home_city = ?, training_goal = ?, updated_at = ? WHERE user_id = ?
    `).run(
      patch.primarySport ?? current.primarySport,
      patch.preferredHand === undefined ? current.preferredHand : patch.preferredHand,
      patch.skillLevel === undefined ? current.skillLevel : patch.skillLevel,
      patch.homeCity === undefined ? current.homeCity : patch.homeCity,
      patch.trainingGoal === undefined ? current.trainingGoal : patch.trainingGoal,
      updatedAt, userId
    );
    return this.sportProfile(userId);
  }

  privacyPreferences(userId: string): Record<string, unknown> {
    const now = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO privacy_preferences (user_id, updated_at)
      VALUES (?, ?) ON CONFLICT(user_id) DO NOTHING
    `).run(userId, now);
    const row = this.database.prepare("SELECT * FROM privacy_preferences WHERE user_id = ?").get(userId) as Record<string, unknown>;
    return privacyPreferencesDTO(row);
  }

  updatePrivacyPreferences(userId: string, input: {
    defaultRecordingVisibility: string;
    autoCloudUpload: boolean;
    allowAnalysis: boolean;
    allowCommunityReuse: boolean;
    locationSharing: boolean;
    analyticsConsent: boolean;
  }): Record<string, unknown> {
    this.privacyPreferences(userId);
    this.database.prepare(`
      UPDATE privacy_preferences SET default_recording_visibility = ?, auto_cloud_upload = ?,
        allow_analysis = ?, allow_community_reuse = ?, location_sharing = ?,
        analytics_consent = ?, updated_at = ? WHERE user_id = ?
    `).run(
      input.defaultRecordingVisibility, Number(input.autoCloudUpload), Number(input.allowAnalysis),
      Number(input.allowCommunityReuse), Number(input.locationSharing), Number(input.analyticsConsent),
      new Date().toISOString(), userId
    );
    return this.privacyPreferences(userId);
  }

  sportsSummary(userId: string, range: "7d" | "30d" | "90d" | "all"): Record<string, unknown> {
    const days = range === "all" ? null : Number(range.slice(0, -1));
    const cutoff = days ? new Date(Date.now() - days * 86_400_000).toISOString() : null;
    const condition = cutoff
      ? "recording_sessions.user_id = ? AND recording_sessions.created_at >= ?"
      : "recording_sessions.user_id = ?";
    const params = cutoff ? [userId, cutoff] : [userId];
    const aggregate = this.database.prepare(`
      SELECT COUNT(*) AS session_count,
        COALESCE(SUM(MAX(0, (julianday(ended_at) - julianday(started_at)) * 86400)), 0) AS total_duration,
        COALESCE(SUM((SELECT COUNT(*) FROM highlights WHERE highlights.recording_session_id = recording_sessions.id)), 0) AS highlight_count
      FROM recording_sessions WHERE ${condition}
    `).get(...params) as { session_count: number; total_duration: number; highlight_count: number };
    const activity = this.database.prepare(`
      SELECT id, title,
        MAX(0, (julianday(ended_at) - julianday(started_at)) * 86400) AS duration_seconds,
        (SELECT COUNT(*) FROM highlights WHERE highlights.recording_session_id = recording_sessions.id) AS highlight_count,
        created_at
      FROM recording_sessions WHERE ${condition} ORDER BY created_at DESC LIMIT 8
    `).all(...params) as Array<Record<string, unknown>>;
    const trend = this.database.prepare(`
      SELECT substr(recording_sessions.created_at, 1, 10) AS day, COUNT(*) AS session_count,
        COALESCE(SUM(MAX(0, (julianday(ended_at) - julianday(started_at)) * 86400)), 0) AS duration_seconds,
        COALESCE(SUM((SELECT COUNT(*) FROM highlights WHERE highlights.recording_session_id = recording_sessions.id)), 0) AS highlight_count
      FROM recording_sessions WHERE ${condition}
      GROUP BY substr(recording_sessions.created_at, 1, 10) ORDER BY day ASC
    `).all(...params) as Array<Record<string, unknown>>;
    return {
      range,
      sessionCount: Number(aggregate.session_count),
      totalDuration: Math.round(Number(aggregate.total_duration)),
      highlightCount: Number(aggregate.highlight_count),
      recentActivity: activity.map((row) => ({
        sessionId: row.id, title: row.title, duration: Math.round(Number(row.duration_seconds)),
        highlightCount: Number(row.highlight_count), createdAt: row.created_at
      })),
      trend: trend.map((row) => ({
        date: row.day, sessionCount: Number(row.session_count),
        duration: Math.round(Number(row.duration_seconds)), highlightCount: Number(row.highlight_count)
      })),
      movementMetrics: null,
      rallyMetrics: null
    };
  }

  mediaDeletionImpact(videoId: string, userId: string): Record<string, unknown> | undefined {
    const video = this.database.prepare("SELECT id FROM videos WHERE id = ? AND user_id = ?").get(videoId, userId);
    if (!video) return undefined;
    const row = this.database.prepare(`
      SELECT
        (SELECT COUNT(*) FROM posts WHERE video_id = ? AND status <> 'deleted' AND deleted_at IS NULL) AS posts,
        (SELECT COUNT(*) FROM highlight_clips WHERE video_id = ?) AS highlights,
        (SELECT COUNT(*) FROM ai_jobs WHERE video_id = ?) AS analyses
    `).get(videoId, videoId, videoId) as { posts: number; highlights: number; analyses: number };
    return { videoId, postCount: Number(row.posts), derivedHighlightCount: Number(row.highlights), analysisCount: Number(row.analyses), requiresConfirmation: Number(row.posts) > 0 };
  }

  deleteOwnedPost(postId: string, userId: string): boolean {
    const now = new Date().toISOString();
    const result = this.database.prepare(`
      UPDATE posts SET status = 'deleted', deleted_at = ?, updated_at = ?
      WHERE id = ? AND user_id = ? AND deleted_at IS NULL
    `).run(now, now, postId, userId);
    return Number(result.changes) > 0;
  }

  releaseOrphanedCommunityRendition(postId: string, userId: string) {
    const row = this.database.prepare(`
      SELECT media_variants.id AS variant_id, media_variants.video_id
      FROM post_media
      JOIN posts ON posts.id = post_media.post_id
      JOIN media_variants ON media_variants.id = post_media.media_variant_id
      WHERE posts.id = ? AND posts.user_id = ? AND media_variants.variant = 'community_playback'
      LIMIT 1
    `).get(postId, userId) as { variant_id: string; video_id: string } | undefined;
    if (!row) return { renditionReleased: false, activeReferenceCount: 0, videoId: null };
    const count = this.database.prepare(`
      SELECT COUNT(*) AS count
      FROM post_media JOIN posts ON posts.id = post_media.post_id
      WHERE post_media.media_variant_id = ? AND posts.deleted_at IS NULL AND posts.status = 'published'
    `).get(row.variant_id) as { count: number };
    const activeReferenceCount = Number(count.count);
    if (activeReferenceCount > 0) {
      return { renditionReleased: false, activeReferenceCount, videoId: row.video_id };
    }
    this.database.prepare("DELETE FROM post_media WHERE post_id = ? AND media_variant_id = ?").run(postId, row.variant_id);
    this.database.prepare(`
      DELETE FROM media_variants
      WHERE user_id = ? AND video_id = ? AND variant IN ('community_playback', 'proxy')
    `).run(userId, row.video_id);
    return { renditionReleased: true, activeReferenceCount: 0, videoId: row.video_id };
  }

  deletePostsForVideo(videoId: string, userId: string): number {
    const result = this.database.prepare("DELETE FROM posts WHERE video_id = ? AND user_id = ?").run(videoId, userId);
    return Number(result.changes);
  }

  beginAccountDeletion(userId: string): { id: string; state: string; files: AccountDeletionFiles } {
    const id = randomUUID();
    const now = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO account_deletion_jobs (id, user_id, state, created_at, updated_at)
      VALUES (?, ?, 'pending', ?, ?)
    `).run(id, userId, now, now);
    const videos = this.database.prepare(`
      SELECT videos.storage_filename, video_covers.storage_filename AS cover_filename
      FROM videos LEFT JOIN video_covers ON video_covers.video_id = videos.id WHERE videos.user_id = ?
    `).all(userId) as Array<{ storage_filename: string; cover_filename: string | null }>;
    const images = this.database.prepare("SELECT storage_filename FROM user_files WHERE user_id = ?")
      .all(userId) as Array<{ storage_filename: string }>;
    const aiExports = this.database.prepare(`
      SELECT highlight_clips.storage_filename, highlight_clips.cover_filename
      FROM highlight_clips JOIN videos ON videos.id = highlight_clips.video_id
      WHERE videos.user_id = ?
    `).all(userId) as Array<{ storage_filename: string | null; cover_filename: string | null }>;
    this.database.prepare("UPDATE account_deletion_jobs SET state = 'cleaning', updated_at = ? WHERE id = ?").run(now, id);
    return {
      id,
      state: "cleaning",
      files: {
        videos: videos.map((row) => ({ storageFilename: row.storage_filename, coverFilename: row.cover_filename })),
        images: images.map((row) => row.storage_filename),
        aiExports: aiExports.flatMap((row) => [row.storage_filename, row.cover_filename])
          .filter((filename): filename is string => Boolean(filename))
      }
    };
  }

  completeAccountDeletion(jobId: string, userId: string): void {
    this.database.prepare("DELETE FROM users WHERE id = ?").run(userId);
    this.database.prepare("UPDATE account_deletion_jobs SET state = 'completed', updated_at = ? WHERE id = ?")
      .run(new Date().toISOString(), jobId);
  }

  createDataExportJob(userId: string, scopes: string[]): Record<string, unknown> {
    const id = randomUUID();
    const now = new Date().toISOString();
    this.database.prepare(`
      INSERT INTO data_export_jobs (id, user_id, scopes_json, state, error_message, created_at, updated_at)
      VALUES (?, ?, ?, 'not_implemented', '服务器尚未实现导出文件生成。', ?, ?)
    `).run(id, userId, JSON.stringify(scopes), now, now);
    return this.dataExportJob(userId, id)!;
  }

  dataExportJob(userId: string, id: string): Record<string, unknown> | undefined {
    const row = this.database.prepare("SELECT * FROM data_export_jobs WHERE id = ? AND user_id = ?")
      .get(id, userId) as Record<string, unknown> | undefined;
    if (!row) return undefined;
    return {
      id: row.id,
      scopes: parseStringArray(String(row.scopes_json)),
      state: row.state,
      downloadPath: row.download_path,
      message: row.error_message,
      createdAt: row.created_at,
      updatedAt: row.updated_at
    };
  }

  private runMigrations(): void {
    this.migrateUsersToAccountNumbers();
    this.database.exec("DROP TABLE IF EXISTS registration_verification_codes");
    this.ensureRuntimeTables();
    this.ensureColumn("users", "status", "TEXT NOT NULL DEFAULT 'active'");
    this.ensureColumn("posts", "status", "TEXT NOT NULL DEFAULT 'published'");
    this.ensureColumn("posts", "moderation_state", "TEXT NOT NULL DEFAULT 'visible'");
    this.ensureColumn("posts", "visibility", "TEXT NOT NULL DEFAULT 'public'");
    this.ensureColumn("posts", "location", "TEXT");
    this.ensureColumn("posts", "deleted_at", "TEXT");
    this.ensureColumn("posts", "updated_at", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("post_media", "media_variant_id", "TEXT");
    this.ensureColumn("post_media", "user_file_id", "TEXT");
    this.ensureColumn("post_media", "aspect_ratio", "REAL NOT NULL DEFAULT 1");
    this.database.exec("CREATE INDEX IF NOT EXISTS post_media_user_file_idx ON post_media(user_file_id)");
    this.ensureColumn("videos", "visibility", "TEXT NOT NULL DEFAULT 'visible'");
    this.ensureColumn("media_assets", "resolution", "TEXT");
    this.ensureColumn("media_assets", "frame_rate", "INTEGER");
    this.ensureColumn("media_assets", "session_state", "TEXT");
    this.ensureColumn("media_assets", "camera_slot_ids", "TEXT");
    this.ensureColumn("media_assets", "active_slot_id", "TEXT");
    this.ensureColumn("media_assets", "capture_mode", "TEXT");
    this.ensureColumn("media_assets", "failure_reason", "TEXT");
    this.ensureColumn("media_assets", "visibility", "TEXT NOT NULL DEFAULT 'private'");
    this.ensureColumn("recording_sessions", "visibility", "TEXT NOT NULL DEFAULT 'private'");
    this.ensureColumn("highlights", "visibility", "TEXT NOT NULL DEFAULT 'private'");
    this.ensureColumn("devices", "model", "TEXT");
    this.ensureColumn("devices", "firmware_version", "TEXT");
    this.ensureColumn("devices", "temperature_celsius", "REAL");
    this.ensureColumn("devices", "capabilities_json", "TEXT NOT NULL DEFAULT '[]'");
    this.ensureColumn("media_upload_sessions", "asset_id", "TEXT");
    this.ensureColumn("media_upload_sessions", "content_identifier", "TEXT");
    this.ensureColumn("media_upload_sessions", "checksum_sha256", "TEXT");
    this.ensureColumn("media_processing_jobs", "idempotency_key", "TEXT");
    this.ensureColumn("media_processing_jobs", "job_type", "TEXT NOT NULL DEFAULT 'community_transcode'");
    this.ensureColumn("media_processing_jobs", "processor_version", "TEXT NOT NULL DEFAULT 'unassigned'");
    this.ensureColumn("media_processing_jobs", "progress", "REAL NOT NULL DEFAULT 0");
    this.ensureColumn("media_processing_jobs", "retry_count", "INTEGER NOT NULL DEFAULT 0");
    this.ensureColumn("media_processing_jobs", "started_at", "TEXT");
    this.ensureColumn("media_processing_jobs", "completed_at", "TEXT");
    this.ensureColumn("media_variants", "storage_path", "TEXT");
    this.ensureColumn("media_variants", "mime_type", "TEXT");
    this.ensureColumn("media_variants", "container", "TEXT");
    this.ensureColumn("media_variants", "size_bytes", "INTEGER NOT NULL DEFAULT 0");
    this.ensureColumn("media_variants", "checksum_sha256", "TEXT");
    this.ensureColumn("media_variants", "duration_seconds", "REAL");
    this.ensureColumn("devices", "protocol_version", "TEXT");
    this.ensureColumn("devices", "clock_offset_ms", "INTEGER");
    this.ensureColumn("devices", "camera_status", "TEXT");
    this.ensureColumn("devices", "health_state", "TEXT");
    this.ensureColumn("media_release_evidence", "reviewer", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("media_release_evidence", "review_decision", "TEXT NOT NULL DEFAULT 'pending'");
    this.ensureColumn("media_release_evidence", "review_note", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("media_release_evidence", "reviewed_at", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("ai_providers", "fallback_priority", "INTEGER NOT NULL DEFAULT 100");
    this.ensureColumn("ai_providers", "last_test_status", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("ai_providers", "last_tested_at", "TEXT NOT NULL DEFAULT ''");
    this.ensureColumn("ai_providers", "last_test_latency_ms", "INTEGER");
    this.ensureColumn("ai_providers", "last_test_model_count", "INTEGER NOT NULL DEFAULT 0");
    this.ensureColumn("ai_providers", "last_test_message", "TEXT NOT NULL DEFAULT ''");
    this.database.exec(`
      CREATE TABLE IF NOT EXISTS schema_migrations (
        version INTEGER PRIMARY KEY,
        name TEXT NOT NULL,
        applied_at TEXT NOT NULL
      ) STRICT;
      CREATE UNIQUE INDEX IF NOT EXISTS idx_media_upload_asset_active
        ON media_upload_sessions (user_id, asset_id) WHERE asset_id IS NOT NULL;
      CREATE UNIQUE INDEX IF NOT EXISTS idx_media_processing_idempotency
        ON media_processing_jobs (idempotency_key) WHERE idempotency_key IS NOT NULL;
      CREATE TABLE IF NOT EXISTS feature_flags (
        namespace TEXT NOT NULL,
        flag TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 0 CHECK (enabled IN (0, 1)),
        updated_at TEXT NOT NULL,
        PRIMARY KEY (namespace, flag)
      ) STRICT;
      CREATE TABLE IF NOT EXISTS telemetry_events (
        event_id TEXT PRIMARY KEY,
        user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
        schema_version INTEGER NOT NULL,
        name TEXT NOT NULL,
        occurred_at TEXT NOT NULL,
        environment TEXT NOT NULL,
        session_id TEXT,
        resource_id TEXT,
        error_code TEXT,
        duration_milliseconds INTEGER,
        received_at TEXT NOT NULL
      ) STRICT;
    `);
    this.recordSchemaMigration(4, "profile_platform_phase4");
    this.recordSchemaMigration(5, "community_hls_renditions");
  }

  private recordSchemaMigration(version: number, name: string): void {
    this.database.prepare(`
      INSERT INTO schema_migrations (version, name, applied_at) VALUES (?, ?, ?)
      ON CONFLICT(version) DO NOTHING
    `).run(version, name, new Date().toISOString());
  }

  private migrateUsersToAccountNumbers(): void {
    const columns = this.database.prepare("PRAGMA table_info(users)").all() as Array<{
      name: string;
      notnull: number;
    }>;
    const emailColumn = columns.find((column) => column.name === "email");
    const hasAccountNumber = columns.some((column) => column.name === "account_number");
    if (hasAccountNumber && emailColumn?.notnull === 0) return;

    const accountNumberExpression = hasAccountNumber ? "account_number" : "NULL";
    this.database.exec("PRAGMA foreign_keys = OFF");
    try {
      this.database.exec(`
        BEGIN IMMEDIATE;
        CREATE TABLE users_v2 (
          id TEXT PRIMARY KEY,
          account_number TEXT UNIQUE
            CHECK (account_number IS NULL OR (length(account_number) = 8 AND account_number NOT GLOB '*[^0-9]*')),
          email TEXT UNIQUE COLLATE NOCASE,
          password_hash TEXT NOT NULL,
          nickname TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'active',
          created_at TEXT NOT NULL
        ) STRICT;
        INSERT INTO users_v2 (id, account_number, email, password_hash, nickname, status, created_at)
        SELECT id, ${accountNumberExpression}, email, password_hash, nickname, status, created_at FROM users;
        DROP TABLE users;
        ALTER TABLE users_v2 RENAME TO users;
        COMMIT;
      `);
    } catch (error) {
      try { this.database.exec("ROLLBACK"); } catch {}
      throw error;
    } finally {
      this.database.exec("PRAGMA foreign_keys = ON");
    }

    const violations = this.database.prepare("PRAGMA foreign_key_check").all();
    if (violations.length > 0) {
      throw new Error("users account-number migration violated foreign-key integrity");
    }
  }

  private ensureRuntimeTables(): void {
    this.database.exec(`
      CREATE TABLE IF NOT EXISTS profiles (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        username TEXT NOT NULL UNIQUE COLLATE NOCASE,
        display_name TEXT NOT NULL,
        avatar_path TEXT,
        bio TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS subscriptions (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
        status TEXT NOT NULL DEFAULT 'free',
        plan_id TEXT NOT NULL DEFAULT 'free',
        plan_name TEXT NOT NULL DEFAULT 'Free',
        provider TEXT NOT NULL DEFAULT 'backend',
        source TEXT NOT NULL DEFAULT 'local',
        entitlements_json TEXT NOT NULL DEFAULT '[]',
        cloud_quota_bytes INTEGER NOT NULL DEFAULT 2147483648,
        started_at TEXT,
        expires_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS notifications (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        type TEXT NOT NULL,
        title TEXT NOT NULL,
        body TEXT NOT NULL DEFAULT '',
        payload_json TEXT NOT NULL DEFAULT '{}',
        read_at TEXT,
        created_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS post_media (
        id TEXT PRIMARY KEY,
        post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
        media_asset_id TEXT REFERENCES media_assets(id) ON DELETE SET NULL,
        user_file_id TEXT REFERENCES user_files(id) ON DELETE SET NULL,
        video_id TEXT REFERENCES videos(id) ON DELETE SET NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        aspect_ratio REAL NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS collections (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        title TEXT NOT NULL,
        visibility TEXT NOT NULL DEFAULT 'private',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS collection_items (
        id TEXT PRIMARY KEY,
        collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
        post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
        video_id TEXT REFERENCES videos(id) ON DELETE CASCADE,
        media_asset_id TEXT REFERENCES media_assets(id) ON DELETE CASCADE,
        created_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS recording_sessions (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        title TEXT NOT NULL DEFAULT '',
        court_name TEXT NOT NULL DEFAULT '',
        capture_mode TEXT,
        status TEXT NOT NULL DEFAULT 'local_saved',
        started_at TEXT,
        ended_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS courts (
        id TEXT PRIMARY KEY,
        venue_id TEXT NOT NULL REFERENCES venues(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS matches (
        id TEXT PRIMARY KEY,
        venue_id TEXT REFERENCES venues(id) ON DELETE SET NULL,
        court_id TEXT REFERENCES courts(id) ON DELETE SET NULL,
        creator_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
        title TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        scheduled_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS match_participants (
        id TEXT PRIMARY KEY,
        match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        role TEXT NOT NULL DEFAULT 'player',
        status TEXT NOT NULL DEFAULT 'joined',
        created_at TEXT NOT NULL
      ) STRICT;

      CREATE TABLE IF NOT EXISTS highlights (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        recording_session_id TEXT REFERENCES recording_sessions(id) ON DELETE SET NULL,
        media_asset_id TEXT REFERENCES media_assets(id) ON DELETE SET NULL,
        title TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'ready',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      ) STRICT;
    `);
  }

  private ensureColumn(table: string, column: string, definition: string): void {
    const columns = this.database.prepare(`PRAGMA table_info(${table})`).all() as Array<{ name: string }>;
    if (!columns.some((c) => c.name === column)) {
      this.database.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${definition}`);
    }
  }

  private adminUsers(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT users.id, users.account_number, users.nickname, users.status, users.created_at,
        COUNT(videos.id) AS video_count
      FROM users
      LEFT JOIN videos ON videos.user_id = users.id
      GROUP BY users.id
      ORDER BY users.created_at DESC
    `).all() as Array<{ id: string; account_number: string | null; nickname: string; status: string; created_at: string; video_count: number }>;
    return rows.map((row) => ({
      id: row.id,
      name: row.nickname,
      contact: row.account_number ?? "未分配数字账号",
      level: "会员",
      videos: Number(row.video_count),
      status: userStatusLabel(row.status),
      joined: row.created_at.slice(0, 10)
    }));
  }

  private adminContent(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT posts.id, posts.title, posts.category, posts.status, posts.created_at,
        users.nickname AS author,
        COUNT(post_likes.user_id) AS like_count
      FROM posts
      JOIN users ON users.id = posts.user_id
      LEFT JOIN post_likes ON post_likes.post_id = posts.id
      GROUP BY posts.id
      ORDER BY posts.created_at DESC
    `).all() as Array<{ id: string; title: string; category: string; status: string; created_at: string; author: string; like_count: number }>;
    return rows.map((row) => ({
      id: row.id,
      title: row.title,
      type: row.category,
      author: row.author,
      likes: Number(row.like_count),
      status: postStatusLabel(row.status),
      updated: row.created_at.slice(0, 10)
    }));
  }

  private adminArenaPosts(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT posts.id, posts.title, posts.category, posts.status,
        users.nickname AS author,
        COUNT(DISTINCT post_likes.user_id) AS like_count,
        COUNT(DISTINCT comments.id) AS comment_count
      FROM posts
      JOIN users ON users.id = posts.user_id
      LEFT JOIN post_likes ON post_likes.post_id = posts.id
      LEFT JOIN comments ON comments.post_id = posts.id
      GROUP BY posts.id
      ORDER BY posts.created_at DESC
    `).all() as Array<{
      id: string;
      title: string;
      category: string;
      status: string;
      author: string;
      like_count: number;
      comment_count: number;
    }>;
    if (rows.length === 0) {
      return this.adminGenericResource("arena-posts");
    }
    return rows.map((row) => {
      const engagement = Number(row.like_count) + Number(row.comment_count);
      return {
        id: row.id,
        title: row.title,
        category: row.category,
        author: row.author,
        engagement,
        risk: row.status === "hidden" ? "高" : engagement < 3 ? "中" : "低",
        status: row.status === "hidden" ? "已下架" : postStatusLabel(row.status)
      };
    });
  }

  private adminRecordings(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT videos.id, videos.title, videos.court_name, videos.duration_seconds,
        videos.status, videos.visibility, videos.size_bytes, videos.created_at,
        users.nickname AS owner
      FROM videos
      JOIN users ON users.id = videos.user_id
      ORDER BY videos.created_at DESC
    `).all() as Array<{ id: string; title: string; court_name: string; duration_seconds: number; status: string; visibility: string; size_bytes: number; created_at: string; owner: string }>;
    return rows.map((row) => ({
      id: row.id,
      title: row.title,
      user: row.owner,
      court: row.court_name,
      duration: durationLabel(Number(row.duration_seconds)),
      size: `${Math.round(Number(row.size_bytes) / 1048576)}MB`,
      markers: 0,
      ai: "等待同步",
      status: row.visibility === "hidden" ? "已隐藏" : recordingStatusLabel(row.status),
      created: row.created_at.slice(0, 10)
    }));
  }

  private adminHighlights(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT highlight_clips.id, highlight_clips.title, highlight_clips.duration_seconds,
        highlight_clips.status, highlight_clips.created_at, videos.title AS source,
        users.nickname AS owner
      FROM highlight_clips
      LEFT JOIN videos ON videos.id = highlight_clips.video_id
      LEFT JOIN users ON users.id = videos.user_id
      ORDER BY highlight_clips.created_at DESC
    `).all() as Array<{
      id: string;
      title: string;
      duration_seconds: number;
      status: string;
      created_at: string;
      source: string | null;
      owner: string | null;
    }>;
    if (rows.length === 0) {
      return this.adminGenericResource("highlights");
    }
    return rows.map((row) => ({
      id: row.id,
      title: row.title,
      type: Number(row.duration_seconds) <= 20 ? "短高光" : "集锦",
      source: row.source ?? "—",
      owner: row.owner ?? "—",
      score: "—",
      export: row.status === "exported" ? "已导出" : highlightStatusLabel(row.status),
      status: highlightStatusLabel(row.status)
    }));
  }

  private adminStorage(): Record<string, unknown>[] {
    const videos = this.database.prepare(`
      SELECT videos.id, videos.title, videos.size_bytes, videos.status, videos.visibility,
        users.nickname AS owner
      FROM videos
      JOIN users ON users.id = videos.user_id
      ORDER BY videos.created_at DESC
      LIMIT 100
    `).all() as Array<{ id: string; title: string; size_bytes: number; status: string; visibility: string; owner: string }>;
    const files = this.database.prepare(`
      SELECT user_files.id, user_files.title, user_files.kind, user_files.size_bytes,
        users.nickname AS owner
      FROM user_files
      JOIN users ON users.id = user_files.user_id
      ORDER BY user_files.created_at DESC
      LIMIT 100
    `).all() as Array<{ id: string; title: string; kind: string; size_bytes: number; owner: string }>;
    const rows = [
      ...videos.map((row) => ({
        id: row.id,
        bucket: "uploads",
        asset: row.title,
        size: sizeLabel(Number(row.size_bytes)),
        owner: row.owner,
        policy: "录像",
        status: row.visibility === "hidden" ? "已隔离" : recordingStatusLabel(row.status)
      })),
      ...files.map((row) => ({
        id: row.id,
        bucket: "images",
        asset: row.title,
        size: sizeLabel(Number(row.size_bytes)),
        owner: row.owner,
        policy: row.kind,
        status: "正常"
      }))
    ];
    return rows.length > 0 ? rows : this.adminGenericResource("storage");
  }

  private adminAIJobs(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT id, kind, status, video_id, created_at, updated_at
      FROM ai_jobs
      ORDER BY created_at DESC
      LIMIT 100
    `).all() as Array<{ id: string; kind: string; status: string; video_id: string | null; created_at: string; updated_at: string }>;
    return rows.map((row) => ({
      id: row.id,
      kind: row.kind,
      source: row.video_id ?? "—",
      progress: aiJobProgress(row.status),
      status: aiJobStatusLabel(row.status),
      submitted: row.created_at.slice(11, 16)
    }));
  }

  private adminVenues(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT id, name, city, courts, active_users, status
      FROM venues
      ORDER BY created_at DESC
    `).all() as Array<{ id: string; name: string; city: string; courts: number; active_users: number; status: string }>;
    return rows.map((row) => ({
      id: row.id,
      name: row.name,
      city: row.city,
      courts: Number(row.courts),
      active: Number(row.active_users),
      status: venueStatusLabel(row.status)
    }));
  }

  private adminDevices(): Record<string, unknown>[] {
    const rows = this.database.prepare(`
      SELECT devices.id, devices.name, devices.type, devices.battery_percent,
        devices.storage_percent, devices.network_quality, devices.status,
        venues.name AS venue
      FROM devices
      LEFT JOIN venues ON venues.id = devices.venue_id
      ORDER BY devices.updated_at DESC
    `).all() as Array<{ id: string; name: string; type: string; battery_percent: number | null; storage_percent: number | null; network_quality: string; status: string; venue: string | null }>;
    return rows.map((row) => ({
      id: row.id,
      name: row.name,
      venue: row.venue ?? "未绑定",
      type: row.type,
      battery: row.battery_percent === null ? "—" : `${row.battery_percent}%`,
      storage: row.storage_percent === null ? "—" : `${row.storage_percent}%`,
      network: row.network_quality,
      heartbeat: "刚刚",
      status: deviceStatusLabel(row.status)
    }));
  }

  private adminPatchUser(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      this.database.prepare("UPDATE users SET status = ? WHERE id = ?").run(userStatusValue(patch.status), id);
    }
    return this.adminUsers().find((row) => row.id === id);
  }

  private adminPatchPost(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      this.database.prepare("UPDATE posts SET status = ? WHERE id = ?").run(postStatusValue(patch.status), id);
    }
    return this.adminContent().find((row) => row.id === id);
  }

  private adminPatchArenaPost(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      this.database.prepare("UPDATE posts SET status = ? WHERE id = ?").run(arenaPostStatusValue(patch.status), id);
    }
    return this.adminArenaPosts().find((row) => row.id === id)
      ?? this.adminPatchGenericResource("arena-posts", id, patch);
  }

  private adminPatchRecording(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      const value = String(patch.status);
      if (value === "已隐藏") {
        this.database.prepare("UPDATE videos SET visibility = 'hidden' WHERE id = ?").run(id);
      } else {
        this.database.prepare("UPDATE videos SET visibility = 'visible', status = ? WHERE id = ?").run(recordingStatusValue(value), id);
      }
    }
    return this.adminRecordings().find((row) => row.id === id);
  }

  private adminPatchHighlight(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      this.database.prepare("UPDATE highlight_clips SET status = ? WHERE id = ?").run(highlightStatusValue(patch.status), id);
    }
    return this.adminHighlights().find((row) => row.id === id)
      ?? this.adminPatchGenericResource("highlights", id, patch);
  }

  private adminPatchStorage(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      const status = String(patch.status);
      if (status === "已隔离") {
        this.database.prepare("UPDATE videos SET visibility = 'hidden' WHERE id = ?").run(id);
      } else {
        this.database.prepare("UPDATE videos SET visibility = 'visible' WHERE id = ?").run(id);
      }
    }
    return this.adminStorage().find((row) => row.id === id)
      ?? this.adminPatchGenericResource("storage", id, patch);
  }

  private adminPatchAIJob(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      const status = aiJobStatusValue(patch.status);
      this.database.prepare("UPDATE ai_jobs SET status = ?, updated_at = ? WHERE id = ?").run(status, new Date().toISOString(), id);
      this.recordAIJobEvent(id, status);
    }
    return this.adminAIJobs().find((row) => row.id === id);
  }

  private adminPatchVenue(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      this.database.prepare("UPDATE venues SET status = ? WHERE id = ?").run(venueStatusValue(patch.status), id);
    }
    return this.adminVenues().find((row) => row.id === id);
  }

  private adminPatchDevice(id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    if (typeof patch.status === "string") {
      this.database.prepare("UPDATE devices SET status = ?, updated_at = ? WHERE id = ?").run(deviceStatusValue(patch.status), new Date().toISOString(), id);
    }
    return this.adminDevices().find((row) => row.id === id);
  }

  private adminGenericResource(slug: string): Record<string, unknown>[] {
    const seed = genericAdminResourceSeeds[slug];
    if (!seed) return [];
    this.ensureGenericResourceSeed(slug, seed);
    const rows = this.database.prepare(`
      SELECT slug, id, data_json, updated_at
      FROM admin_resource_rows
      WHERE slug = ?
      ORDER BY updated_at DESC, id ASC
    `).all(slug) as unknown as AdminGenericRow[];
    return rows.map((row) => parseAdminRow(row.id, row.data_json));
  }

  private adminPatchGenericResource(slug: string, id: string, patch: Record<string, unknown>): Record<string, unknown> | undefined {
    const seed = genericAdminResourceSeeds[slug];
    if (!seed) return undefined;
    this.ensureGenericResourceSeed(slug, seed);
    const row = this.database.prepare(`
      SELECT slug, id, data_json, updated_at
      FROM admin_resource_rows
      WHERE slug = ? AND id = ?
    `).get(slug, id) as AdminGenericRow | undefined;
    if (!row) return undefined;
    const next = { ...parseAdminRow(row.id, row.data_json), ...patch, id };
    this.database.prepare(`
      UPDATE admin_resource_rows
      SET data_json = ?, updated_at = ?
      WHERE slug = ? AND id = ?
    `).run(JSON.stringify(next), new Date().toISOString(), slug, id);
    return next;
  }

  private ensureGenericResourceSeed(slug: string, seed: Record<string, unknown>[]): void {
    const existing = this.database.prepare("SELECT COUNT(*) AS c FROM admin_resource_rows WHERE slug = ?")
      .get(slug) as { c: number };
    if (Number(existing.c) > 0) return;
    const now = new Date().toISOString();
    const insert = this.database.prepare(`
      INSERT INTO admin_resource_rows (slug, id, data_json, updated_at)
      VALUES (?, ?, ?, ?)
    `);
    for (const row of seed) {
      const id = String(row.id);
      insert.run(slug, id, JSON.stringify(row), now);
    }
  }

  private ensureAIProviderSeeds(): void {
    const existing = this.database.prepare("SELECT COUNT(*) AS c FROM ai_providers")
      .get() as { c: number };
    if (Number(existing.c) > 0) return;
    const now = new Date().toISOString();
    const insert = this.database.prepare(`
      INSERT INTO ai_providers (
        provider_id, provider_name, type, base_url, api_key_masked, api_key_ref,
        default_model, fallback_model, fallback_priority, available_models_json, temperature, max_tokens,
        supports_tool_calling, supports_vision, supports_file_upload, supports_json_mode,
        enabled, is_default, custom, created_at, updated_at
      ) VALUES (?, ?, ?, ?, '', '', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
    `);
    for (const provider of builtinAIProviders) {
      insert.run(
        provider.providerId,
        provider.providerName,
        provider.type,
        provider.baseUrl ?? "",
        provider.defaultModel ?? "",
        provider.fallbackModel ?? "",
        provider.fallbackPriority ?? 100,
        JSON.stringify(provider.availableModels ?? []),
        provider.temperature ?? 0.2,
        provider.maxTokens ?? 4096,
        provider.supportsToolCalling ? 1 : 0,
        provider.supportsVision ? 1 : 0,
        provider.supportsFileUpload ? 1 : 0,
        provider.supportsJsonMode ? 1 : 0,
        provider.enabled ? 1 : 0,
        provider.isDefault ? 1 : 0,
        now,
        now
      );
    }
  }

  private recordAIProviderAudit(input: {
    actor: string;
    action: string;
    providerId: string;
    providerName: string;
    changedFields: string[];
    result: string;
    detail: string;
  }): void {
    this.database.prepare(`
      INSERT INTO ai_provider_audit_logs (
        id, at, actor, action, provider_id, provider_name, changed_fields_json, result, detail
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      randomUUID(),
      new Date().toISOString(),
      input.actor,
      input.action,
      input.providerId,
      input.providerName,
      JSON.stringify(input.changedFields),
      input.result,
      input.detail
    );
  }

  // ── 媒体系统:App 同步上来的真实媒体实体 + 后台聚合读取 ──────────────────

  syncMedia(userId: string, payload: {
    assets?: Array<{ id: string; title: string; courtName?: string; durationSeconds?: number; resolution?: string | null; frameRate?: number | null; sessionState?: string | null; cameraSlotIds?: string[] | null; activeSlotId?: string | null; captureMode?: string | null; failureReason?: string | null; byteSize?: number; uploadState?: string; aiState?: string | null; highlightCount?: number; remoteVideoId?: string | null; createdAt?: string }>;
    aiJobs?: Array<{ id: string; type: string; assetId?: string | null; providerId?: string | null; modelName?: string | null; executedLocally?: boolean; state: string; progress?: number; costEstimate?: number; retryCount?: number; error?: string | null; createdAt?: string; updatedAt?: string }>;
    exports?: Array<{ id: string; timelineName?: string; preset?: string; aspectRatio?: string; state: string; progress?: number; outputSizeBytes?: number | null; createdAt?: string }>;
    audit?: Array<{ id: string; at?: string; actor: string; action: string; subjectType: string; subjectId: string; detail?: string }>;
  }): { assets: number; aiJobs: number; exports: number; audit: number } {
    const now = new Date().toISOString();
    const db = this.database;
    let a = 0, j = 0, e = 0, au = 0;
    for (const x of payload.assets ?? []) {
      const createdAt = x.createdAt ?? now;
      const parsedStart = Date.parse(createdAt);
      const endedAt = Number.isFinite(parsedStart)
        ? new Date(parsedStart + Math.max(0, x.durationSeconds ?? 0) * 1000).toISOString()
        : createdAt;
      db.prepare(`INSERT OR REPLACE INTO media_assets
        (id, user_id, title, court_name, duration_seconds, resolution, frame_rate, session_state, camera_slot_ids, active_slot_id, capture_mode, failure_reason, byte_size, upload_state, ai_state, highlight_count, remote_video_id, created_at, updated_at)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`).run(
        x.id, userId, x.title, x.courtName ?? "", x.durationSeconds ?? 0,
        x.resolution ?? null, x.frameRate ?? null, x.sessionState ?? null,
        x.cameraSlotIds ? JSON.stringify(x.cameraSlotIds) : null,
        x.activeSlotId ?? null, x.captureMode ?? null, x.failureReason ?? null,
        x.byteSize ?? 0,
        x.uploadState ?? "pending", x.aiState ?? null, x.highlightCount ?? 0, x.remoteVideoId ?? null, createdAt, now);
      db.prepare(`
        INSERT INTO recording_sessions (
          id, user_id, title, court_name, capture_mode, status, started_at, ended_at,
          visibility, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'private', ?, ?)
        ON CONFLICT(id) DO UPDATE SET title = excluded.title, court_name = excluded.court_name,
          capture_mode = excluded.capture_mode, status = excluded.status,
          started_at = excluded.started_at, ended_at = excluded.ended_at, updated_at = excluded.updated_at
      `).run(
        x.id, userId, x.title, x.courtName ?? "", x.captureMode ?? null,
        x.sessionState ?? "local_saved", createdAt, endedAt, createdAt, now
      );
      a++;
    }
    for (const x of payload.aiJobs ?? []) {
      const incomingUpdatedAt = x.updatedAt ?? x.createdAt ?? now;
      const existing = db.prepare("SELECT user_id, updated_at FROM media_ai_jobs WHERE id = ?").get(x.id) as
        { user_id: string; updated_at: string } | undefined;
      if (existing && existing.user_id !== userId) continue;
      if (existing?.updated_at && existing.updated_at > incomingUpdatedAt) continue;
      db.prepare(`INSERT OR REPLACE INTO media_ai_jobs
        (id, user_id, type, asset_id, provider_id, model_name, executed_locally, state, progress, cost_estimate, retry_count, error, created_at, updated_at)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`).run(
        x.id, userId, x.type, x.assetId ?? null, x.providerId ?? null, x.modelName ?? null,
        x.executedLocally ? 1 : 0, x.state, x.progress ?? 0, x.costEstimate ?? 0, x.retryCount ?? 0, x.error ?? null, x.createdAt ?? now, now);
      j++;
    }
    for (const x of payload.exports ?? []) {
      db.prepare(`INSERT OR REPLACE INTO media_export_tasks
        (id, user_id, timeline_name, preset, aspect_ratio, state, progress, output_size_bytes, created_at, updated_at)
        VALUES (?,?,?,?,?,?,?,?,?,?)`).run(
        x.id, userId, x.timelineName ?? "", x.preset ?? "", x.aspectRatio ?? "16:9", x.state, x.progress ?? 0, x.outputSizeBytes ?? null, x.createdAt ?? now, now);
      e++;
    }
    for (const x of payload.audit ?? []) {
      db.prepare(`INSERT OR REPLACE INTO media_audit
        (id, user_id, at, actor, action, subject_type, subject_id, detail)
        VALUES (?,?,?,?,?,?,?,?)`).run(
        x.id, userId, x.at ?? now, x.actor, x.action, x.subjectType, x.subjectId, x.detail ?? "");
      au++;
    }
    return { assets: a, aiJobs: j, exports: e, audit: au };
  }

  mediaOverview(userId: string): Record<string, number> {
    const num = (sql: string) => Number((this.database.prepare(sql).get(userId) as { c: number }).c);
    return {
      assets: num("SELECT COUNT(*) c FROM media_assets WHERE user_id = ?"),
      activeUploads: num("SELECT COUNT(*) c FROM media_assets WHERE user_id = ? AND upload_state IN ('pending','uploading')"),
      activeAIJobs: num("SELECT COUNT(*) c FROM media_ai_jobs WHERE user_id = ? AND state NOT IN ('completed','failed','cancelled')"),
      failedJobs: num("SELECT COUNT(*) c FROM media_ai_jobs WHERE user_id = ? AND state = 'failed'"),
      storageBytes: num("SELECT COALESCE(SUM(byte_size),0) c FROM media_assets WHERE user_id = ?"),
    };
  }

  mediaAdminDashboard(): Record<string, number> {
    const num = (sql: string) => Number((this.database.prepare(sql).get() as { c: number }).c);
    return {
      totalAssets: num("SELECT COUNT(*) c FROM media_assets"),
      totalUsers: num("SELECT COUNT(DISTINCT user_id) c FROM media_assets"),
      activeUploads: num("SELECT COUNT(*) c FROM media_assets WHERE upload_state IN ('pending','uploading')"),
      activeAIJobs: num("SELECT COUNT(*) c FROM media_ai_jobs WHERE state NOT IN ('completed','failed','cancelled')"),
      failedJobs: num("SELECT COUNT(*) c FROM media_ai_jobs WHERE state = 'failed'"),
      storageBytes: num("SELECT COALESCE(SUM(byte_size),0) c FROM media_assets"),
    };
  }

  listMediaAssets(limit = 100): unknown[] {
    return this.database.prepare(`
      SELECT media_assets.*, users.nickname AS owner_nickname
      FROM media_assets LEFT JOIN users ON users.id = media_assets.user_id
      ORDER BY media_assets.updated_at DESC LIMIT ?
    `).all(limit);
  }
  listMediaAIJobs(limit = 100): unknown[] {
    return this.database.prepare(`
      SELECT media_ai_jobs.*, users.nickname AS owner_nickname, media_assets.title AS asset_title
      FROM media_ai_jobs
      LEFT JOIN users ON users.id = media_ai_jobs.user_id
      LEFT JOIN media_assets ON media_assets.id = media_ai_jobs.asset_id
      ORDER BY media_ai_jobs.updated_at DESC LIMIT ?
    `).all(limit);
  }
  listUserMediaAIJobs(userId: string, limit = 100): unknown[] {
    return this.database.prepare(`
      SELECT media_ai_jobs.*, media_assets.title AS asset_title
      FROM media_ai_jobs
      LEFT JOIN media_assets ON media_assets.id = media_ai_jobs.asset_id
      WHERE media_ai_jobs.user_id = ?
      ORDER BY media_ai_jobs.updated_at DESC LIMIT ?
    `).all(userId, limit);
  }
  listMediaExports(limit = 100): unknown[] {
    return this.database.prepare(`
      SELECT media_export_tasks.*, users.nickname AS owner_nickname
      FROM media_export_tasks LEFT JOIN users ON users.id = media_export_tasks.user_id
      ORDER BY media_export_tasks.updated_at DESC LIMIT ?
    `).all(limit);
  }
  listMediaAudit(limit = 200): unknown[] {
    return this.database.prepare("SELECT * FROM media_audit ORDER BY at DESC LIMIT ?").all(limit);
  }

  // ── 后台 AI 任务运维(重试 / 取消)──────────────────────────────────────
  getMediaAIJob(id: string): { id: string; user_id: string; type: string; state: string; retry_count: number } | undefined {
    return this.database.prepare("SELECT id, user_id, type, state, retry_count FROM media_ai_jobs WHERE id = ?").get(id) as
      { id: string; user_id: string; type: string; state: string; retry_count: number } | undefined;
  }

  retryMediaAIJob(id: string): void {
    this.database.prepare(
      "UPDATE media_ai_jobs SET state = 'queued', progress = 0, error = NULL, retry_count = retry_count + 1, updated_at = ? WHERE id = ?"
    ).run(new Date().toISOString(), id);
  }

  cancelMediaAIJob(id: string): void {
    this.database.prepare(
      "UPDATE media_ai_jobs SET state = 'cancelled', updated_at = ? WHERE id = ?"
    ).run(new Date().toISOString(), id);
  }

  insertMediaAudit(input: { userId: string; actor: string; action: string; subjectType: string; subjectId: string; detail: string }): void {
    this.database.prepare(
      "INSERT INTO media_audit (id, user_id, at, actor, action, subject_type, subject_id, detail) VALUES (?,?,?,?,?,?,?,?)"
    ).run(randomUUID(), input.userId, new Date().toISOString(), input.actor, input.action, input.subjectType, input.subjectId, input.detail);
  }

  // ── 媒体发布证据归档(运维级,真实落库,替代浏览器 localStorage)──────────
  insertReleaseEvidence(input: {
    operator: string; environment: string; conclusion: string; ready: boolean;
    blockerCount: number; warningCount: number; evidenceText: string; summary: unknown;
  }): MediaReleaseEvidenceRow {
    const id = randomUUID();
    const archivedAt = new Date().toISOString();
    this.database.prepare(
      `INSERT INTO media_release_evidence
        (id, archived_at, operator, environment, conclusion, ready, blocker_count, warning_count, evidence_text, summary_json)
       VALUES (?,?,?,?,?,?,?,?,?,?)`
    ).run(
      id, archivedAt, input.operator, input.environment, input.conclusion,
      input.ready ? 1 : 0, input.blockerCount, input.warningCount, input.evidenceText,
      JSON.stringify(input.summary ?? {})
    );
    return this.getReleaseEvidence(id) as MediaReleaseEvidenceRow;
  }

  listReleaseEvidence(limit = 100): MediaReleaseEvidenceRow[] {
    return this.database.prepare(
      "SELECT * FROM media_release_evidence ORDER BY archived_at DESC LIMIT ?"
    ).all(limit) as MediaReleaseEvidenceRow[];
  }

  getReleaseEvidence(id: string): MediaReleaseEvidenceRow | undefined {
    return this.database.prepare(
      "SELECT * FROM media_release_evidence WHERE id = ?"
    ).get(id) as MediaReleaseEvidenceRow | undefined;
  }

  // 审批/签字:发布经理对归档证据正式接受/退回。更新"最新快照"并追加一条审批历史。
  // 返回更新后的行;归档不存在则 undefined。
  reviewReleaseEvidence(id: string, input: {
    reviewer: string; decision: ReleaseReviewDecision; note: string;
  }): MediaReleaseEvidenceRow | undefined {
    const existing = this.getReleaseEvidence(id);
    if (!existing) return undefined;
    const at = new Date().toISOString();
    this.database.prepare(
      `UPDATE media_release_evidence
         SET reviewer = ?, review_decision = ?, review_note = ?, reviewed_at = ?
       WHERE id = ?`
    ).run(input.reviewer, input.decision, input.note, at, id);
    this.database.prepare(
      `INSERT INTO media_release_evidence_reviews (id, evidence_id, reviewer, decision, note, created_at)
       VALUES (?,?,?,?,?,?)`
    ).run(randomUUID(), id, input.reviewer, input.decision, input.note, at);
    return this.getReleaseEvidence(id);
  }

  // 某条发布证据的完整审批历史,最新在前。
  listReleaseEvidenceReviews(evidenceId: string, limit = 200): MediaReleaseEvidenceReviewRow[] {
    return this.database.prepare(
      "SELECT * FROM media_release_evidence_reviews WHERE evidence_id = ? ORDER BY created_at DESC, id DESC LIMIT ?"
    ).all(evidenceId, limit) as MediaReleaseEvidenceReviewRow[];
  }

  // 发布门禁:是否存在被接受(accepted)的发布证据归档。
  countAcceptedReleaseEvidence(): number {
    const row = this.database.prepare(
      "SELECT COUNT(*) AS n FROM media_release_evidence WHERE review_decision = 'accepted'"
    ).get() as { n: number };
    return Number(row?.n ?? 0);
  }

  // ── 分片可续传上传会话 ───────────────────────────────────────────────
  createUploadSession(input: {
    id: string; userId: string; fileName: string; totalBytes: number; partSize: number;
    mimeType: string; title: string; courtName: string; durationSeconds: number;
    assetId: string; contentIdentifier: string; checksumSHA256: string;
  }): void {
    this.database.prepare(`INSERT INTO media_upload_sessions
      (id, user_id, file_name, total_bytes, part_size, mime_type, title, court_name, duration_seconds,
       asset_id, content_identifier, checksum_sha256, created_at)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`).run(
      input.id, input.userId, input.fileName, input.totalBytes, input.partSize,
      input.mimeType, input.title, input.courtName, input.durationSeconds,
      input.assetId, input.contentIdentifier, input.checksumSHA256, new Date().toISOString());
  }

  findUploadSessionForAsset(userId: string, assetId: string): ReturnType<KwilsDatabase["getUploadSession"]> {
    return this.database.prepare("SELECT * FROM media_upload_sessions WHERE user_id = ? AND asset_id = ?")
      .get(userId, assetId) as ReturnType<KwilsDatabase["getUploadSession"]>;
  }

  getUploadSession(id: string): {
    id: string; user_id: string; file_name: string; total_bytes: number; part_size: number;
    mime_type: string; title: string; court_name: string; duration_seconds: number;
    asset_id: string | null; content_identifier: string | null; checksum_sha256: string | null;
  } | undefined {
    return this.database.prepare("SELECT * FROM media_upload_sessions WHERE id = ?").get(id) as
      { id: string; user_id: string; file_name: string; total_bytes: number; part_size: number; mime_type: string; title: string; court_name: string; duration_seconds: number; asset_id: string | null; content_identifier: string | null; checksum_sha256: string | null } | undefined;
  }

  deleteUploadSession(id: string): void {
    this.database.prepare("DELETE FROM media_upload_sessions WHERE id = ?").run(id);
  }

  recordUploadTermination(input: {
    id: string; userId: string; state: "aborted" | "completed"; videoId?: string;
  }): void {
    this.database.prepare(`
      INSERT INTO media_upload_terminations (id, user_id, state, video_id, terminated_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        state = excluded.state,
        video_id = excluded.video_id,
        terminated_at = excluded.terminated_at
      WHERE media_upload_terminations.user_id = excluded.user_id
    `).run(input.id, input.userId, input.state, input.videoId ?? null, new Date().toISOString());
  }

  getUploadTermination(id: string): {
    id: string; user_id: string; state: "aborted" | "completed"; video_id: string | null; terminated_at: string;
  } | undefined {
    return this.database.prepare("SELECT * FROM media_upload_terminations WHERE id = ?").get(id) as
      { id: string; user_id: string; state: "aborted" | "completed"; video_id: string | null; terminated_at: string } | undefined;
  }
}

function deviceBindingSelect(where: string): string {
  return `
    SELECT device_bindings.id, device_bindings.user_id, device_bindings.device_id,
      device_bindings.role, device_bindings.paired_at, device_bindings.last_seen_at,
      device_bindings.status AS binding_status, device_bindings.nickname,
      devices.name, devices.type, devices.model, devices.firmware_version,
      devices.battery_percent, devices.temperature_celsius, devices.storage_percent,
      devices.network_quality, devices.status AS device_status, devices.capabilities_json,
      devices.protocol_version, devices.clock_offset_ms, devices.camera_status, devices.health_state,
      devices.updated_at AS device_updated_at
    FROM device_bindings JOIN devices ON devices.id = device_bindings.device_id ${where}
  `;
}

function pairingCodeHash(deviceId: string, code: string): string {
  return createHash("sha256").update(`${env.jwtSecret}:${deviceId}:${code}`).digest("hex");
}

function deviceBindingDTO(row: Record<string, unknown>): Record<string, unknown> {
  const bindingStatus = String(row.binding_status);
  const status = bindingStatus === "paired" && String(row.device_status) === "offline" ? "offline" : bindingStatus;
  return {
    id: row.id,
    userId: row.user_id,
    deviceId: row.device_id,
    role: row.role,
    pairedAt: row.paired_at,
    lastSeenAt: row.last_seen_at ?? row.device_updated_at,
    status,
    nickname: row.nickname,
    device: {
      name: row.name,
      model: row.model,
      firmware: row.firmware_version,
      battery: row.battery_percent,
      temperature: row.temperature_celsius,
      storagePercent: row.storage_percent,
      connection: row.device_status,
      protocolVersion: row.protocol_version,
      network: row.network_quality,
      health: row.health_state,
      capabilities: parseStringArray(String(row.capabilities_json ?? "[]"))
    }
  };
}

function sportProfileDTO(row: Record<string, unknown>): Record<string, unknown> {
  return {
    userId: row.user_id,
    primarySport: row.primary_sport,
    preferredHand: row.preferred_hand,
    skillLevel: row.skill_level,
    homeCity: row.home_city,
    trainingGoal: row.training_goal,
    updatedAt: row.updated_at
  };
}

function privacyPreferencesDTO(row: Record<string, unknown>): Record<string, unknown> {
  return {
    defaultRecordingVisibility: row.default_recording_visibility,
    autoCloudUpload: Number(row.auto_cloud_upload) === 1,
    allowAnalysis: Number(row.allow_analysis) === 1,
    allowCommunityReuse: Number(row.allow_community_reuse) === 1,
    locationSharing: Number(row.location_sharing) === 1,
    analyticsConsent: Number(row.analytics_consent) === 1,
    updatedAt: row.updated_at
  };
}

const builtinAIProviders: AIProviderConfigInput[] = [
  {
    providerId: "deepseek",
    providerName: "DeepSeek",
    type: "deepseek",
    baseUrl: "https://api.deepseek.com/v1",
    defaultModel: "deepseek-chat",
    fallbackModel: "deepseek-reasoner",
    availableModels: ["deepseek-chat", "deepseek-reasoner"],
    temperature: 0.2,
    maxTokens: 4096,
    supportsToolCalling: true,
    supportsVision: false,
    supportsFileUpload: false,
    supportsJsonMode: true,
    enabled: true,
    isDefault: true,
    custom: false
  },
  {
    providerId: "openai",
    providerName: "OpenAI",
    type: "openai",
    baseUrl: "https://api.openai.com/v1",
    defaultModel: "gpt-4.1-mini",
    fallbackModel: "gpt-4.1",
    availableModels: ["gpt-4.1-mini", "gpt-4.1"],
    temperature: 0.2,
    maxTokens: 4096,
    supportsToolCalling: true,
    supportsVision: true,
    supportsFileUpload: true,
    supportsJsonMode: true,
    enabled: false,
    isDefault: false,
    custom: false
  },
  {
    providerId: "claude",
    providerName: "Claude",
    type: "claude",
    baseUrl: "https://api.anthropic.com/v1",
    defaultModel: "claude-sonnet-4",
    fallbackModel: "claude-3-5-sonnet",
    availableModels: ["claude-sonnet-4", "claude-3-5-sonnet"],
    temperature: 0.2,
    maxTokens: 4096,
    supportsToolCalling: true,
    supportsVision: true,
    supportsFileUpload: true,
    supportsJsonMode: false,
    enabled: false,
    isDefault: false,
    custom: false
  },
  {
    providerId: "qwen",
    providerName: "通义千问",
    type: "qwen",
    baseUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1",
    defaultModel: "qwen-plus",
    fallbackModel: "qwen-turbo",
    availableModels: ["qwen-plus", "qwen-turbo"],
    temperature: 0.2,
    maxTokens: 4096,
    supportsToolCalling: true,
    supportsVision: true,
    supportsFileUpload: false,
    supportsJsonMode: true,
    enabled: false,
    isDefault: false,
    custom: false
  },
  {
    providerId: "openrouter",
    providerName: "OpenRouter",
    type: "openrouter",
    baseUrl: "https://openrouter.ai/api/v1",
    defaultModel: "openai/gpt-4.1-mini",
    fallbackModel: "deepseek/deepseek-chat",
    availableModels: ["openai/gpt-4.1-mini", "deepseek/deepseek-chat"],
    temperature: 0.2,
    maxTokens: 4096,
    supportsToolCalling: true,
    supportsVision: true,
    supportsFileUpload: false,
    supportsJsonMode: true,
    enabled: false,
    isDefault: false,
    custom: false
  },
  {
    providerId: "ollama",
    providerName: "Ollama Local",
    type: "ollama",
    baseUrl: "http://127.0.0.1:11434/v1",
    defaultModel: "llama3.1",
    fallbackModel: "",
    availableModels: ["llama3.1"],
    temperature: 0.2,
    maxTokens: 4096,
    supportsToolCalling: false,
    supportsVision: false,
    supportsFileUpload: false,
    supportsJsonMode: true,
    enabled: false,
    isDefault: false,
    custom: false
  }
];

function secretMetadata(providerId: string, apiKey: string | undefined): { masked: string; ref: string; storage: AIProviderDTO["secretStorage"] } {
  const trimmed = apiKey?.trim() ?? "";
  if (!trimmed) return { masked: "", ref: "", storage: "missing" };
  const encrypted = encryptLocalProviderSecret(providerId, trimmed);
  if (encrypted) {
    return { masked: maskSecret(trimmed), ref: encrypted, storage: "local_encrypted" };
  }
  return { masked: maskSecret(trimmed), ref: `kms-pending:${providerId}`, storage: "kms_pending" };
}

function maskSecret(value: string): string {
  if (value.length <= 8) return "••••";
  return `${value.slice(0, 4)}••••${value.slice(-4)}`;
}

function aiProviderDTO(row: AIProviderRow): AIProviderDTO {
  return {
    providerId: row.provider_id,
    providerName: row.provider_name,
    type: row.type,
    baseUrl: row.base_url,
    apiKeyMasked: row.api_key_masked,
    apiKeyConfigured: row.api_key_ref.length > 0,
    secretStorage: providerSecretStorage(row.api_key_ref),
    defaultModel: row.default_model,
    fallbackModel: row.fallback_model,
    fallbackPriority: row.fallback_priority,
    availableModels: parseStringList(row.available_models_json),
    temperature: Number(row.temperature),
    maxTokens: Number(row.max_tokens),
    supportsToolCalling: row.supports_tool_calling === 1,
    supportsVision: row.supports_vision === 1,
    supportsFileUpload: row.supports_file_upload === 1,
    supportsJsonMode: row.supports_json_mode === 1,
    enabled: row.enabled === 1,
    isDefault: row.is_default === 1,
    custom: row.custom === 1,
    lastConnectionTest: row.last_tested_at ? {
      status: row.last_test_status,
      testedAt: row.last_tested_at,
      latencyMs: row.last_test_latency_ms === null ? null : Number(row.last_test_latency_ms),
      modelCount: Number(row.last_test_model_count),
      message: row.last_test_message
    } : null,
    createdAt: row.created_at,
    updatedAt: row.updated_at
  };
}

function providerSecretStorage(ref: string): AIProviderDTO["secretStorage"] {
  if (!ref) return "missing";
  if (ref.startsWith("local-encrypted:")) return "local_encrypted";
  return "kms_pending";
}

function localProviderSecretKey(): Buffer | undefined {
  const value = process.env.KWILS_AI_PROVIDER_SECRET_KEY?.trim() ?? "";
  if (value.length < 32) return undefined;
  return createHash("sha256").update(value, "utf8").digest();
}

function providerSecretAAD(providerId: string): Buffer {
  return Buffer.from(`kwils-ai-provider:${providerId}`, "utf8");
}

function encryptLocalProviderSecret(providerId: string, value: string): string | undefined {
  const key = localProviderSecretKey();
  if (!key) return undefined;
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  cipher.setAAD(providerSecretAAD(providerId));
  const encrypted = Buffer.concat([cipher.update(value, "utf8"), cipher.final()]);
  const tag = cipher.getAuthTag();
  return [
    "local-encrypted",
    iv.toString("base64url"),
    tag.toString("base64url"),
    encrypted.toString("base64url")
  ].join(":");
}

function decryptLocalProviderSecret(providerId: string, ref: string): string | undefined {
  const key = localProviderSecretKey();
  if (!key || !ref.startsWith("local-encrypted:")) return undefined;
  const [, ivText, tagText, encryptedText] = ref.split(":");
  if (!ivText || !tagText || !encryptedText) return undefined;
  try {
    const decipher = createDecipheriv("aes-256-gcm", key, Buffer.from(ivText, "base64url"));
    decipher.setAAD(providerSecretAAD(providerId));
    decipher.setAuthTag(Buffer.from(tagText, "base64url"));
    return Buffer.concat([
      decipher.update(Buffer.from(encryptedText, "base64url")),
      decipher.final()
    ]).toString("utf8");
  } catch {
    return undefined;
  }
}

function aiProviderAuditDTO(row: AIProviderAuditRow): AIProviderAuditDTO {
  return {
    id: row.id,
    at: row.at,
    actor: row.actor,
    action: row.action,
    providerId: row.provider_id,
    providerName: row.provider_name,
    changedFields: parseStringList(row.changed_fields_json),
    result: row.result,
    detail: row.detail
  };
}

function parseStringList(value: string): string[] {
  try {
    const parsed = JSON.parse(value) as unknown;
    return Array.isArray(parsed) ? parsed.filter((item): item is string => typeof item === "string") : [];
  } catch {
    return [];
  }
}

const genericAdminResourceSeeds: Record<string, Record<string, unknown>[]> = {
  reports: [
    { id: "rep-open-1", target: "Arena 帖子:线下交易球拍请先转账", reason: "诈骗风险", reporter: "Beta 球友", status: "待处理", created: "2026-06-20 10:00" },
    { id: "rep-done-1", target: "评论:辱骂内容", reason: "辱骂", reporter: "教练 Lina", status: "已处理", created: "2026-06-19 21:33" }
  ],
  matches: [
    { id: "match-beta-1", title: "今晚 7:30 双打缺 1 人", venue: "青岛羽羽中心", time: "今晚 19:30", people: "3/4", fee: "AA", status: "报名中" },
    { id: "match-beta-2", title: "周末男双对抗", venue: "深圳湾体育中心", time: "周日 10:00", people: "4/4", fee: "AA", status: "已满" }
  ],
  membership: [
    { id: "mem-beta-1", member: "Beta 体验账号", plan: "Pro Beta", quota: "0/200GB", renewal: "本次不含真实支付", source: "Beta 邀请", status: "已激活" },
    { id: "mem-beta-2", member: "开发测试账号", plan: "Trial", quota: "0/30GB", renewal: "手动开通", source: "开发环境", status: "已暂停" }
  ],
  "arena-posts": [
    { id: "arena-seed-1", title: "连续防守 26 拍,这段 AI 高光能剪出来吗", category: "高光", author: "教练 Lina", engagement: 144, risk: "低", status: "已推荐" },
    { id: "arena-seed-2", title: "线下交易球拍请先转账", category: "装备", author: "陌生卖家", engagement: 4, risk: "高", status: "待审核" }
  ],
  highlights: [
    { id: "hi-seed-1", title: "连续防守后反杀", type: "多拍", source: "Capture 回放", score: "91", export: "已导出", status: "已生成" },
    { id: "hi-seed-2", title: "网前封网 8 秒", type: "杀球", source: "反手接杀专项", score: "87", export: "排队中", status: "待复核" }
  ],
  storage: [
    { id: "st-local-1", bucket: "local-device", asset: "Capture 本机录像", size: "0MB", owner: "Beta 账号", policy: "本机", status: "正常" },
    { id: "st-cloud-1", bucket: "OSS", asset: "云端上传占位", size: "0MB", owner: "系统", policy: "云端 Beta", status: "校验中" }
  ],
  datasets: [
    { id: "ds-player", name: "badminton_challenge(球员检测)", task: "检测", samples: "151/27", version: "v1", license: "CC0", status: "就绪" },
    { id: "ds-court", name: "court_keypoints", task: "检测", samples: "0", version: "自采 v0", license: "自采", status: "构建中" }
  ],
  annotation: [
    { id: "ann-court-1", task: "球场四角点标注", dataset: "court_keypoints", annotator: "标注组 A", progress: 64, status: "进行中" },
    { id: "ann-player-1", task: "球员框 + ID", dataset: "badminton_challenge", annotator: "标注组 B", progress: 100, status: "待质检" }
  ],
  training: [
    { id: "train-local-1", name: "player_detection_baseline", base: "YOLOv8n", progress: 100, metric: "0.995", status: "已完成", started: "2026-06-10 18:00" },
    { id: "train-stage-1", name: "court_detector_v0", base: "YOLOv8n", progress: 42, metric: "—", status: "进行中", started: "2026-06-10 20:10" }
  ],
  models: [
    { id: "model-player-1", name: "player_detection_baseline", version: "v1", task: "检测", metric: "0.995", size: "6.2MB", format: "PyTorch", status: "灰度" },
    { id: "model-court-1", name: "court_detector", version: "v0", task: "检测", metric: "待验证", size: "—", format: "CoreML(待导出)", status: "未发布" }
  ],
  courts: [
    { id: "court-qdyy-1", name: "1 号场", venue: "青岛羽羽中心", today: "6 场", calibrated: "已校准", status: "使用中" },
    { id: "court-qdyy-2", name: "2 号场", venue: "青岛羽羽中心", today: "4 场", calibrated: "已校准", status: "空闲" }
  ],
  "content-review": [
    { id: "review-post-1", content: "高光:这拍网前封得太干净了", type: "高光", risk: "低", submitted: "10:02", status: "待审核" },
    { id: "review-post-2", content: "帖子:线下交易请加微信", type: "帖子", risk: "高", submitted: "09:55", status: "待审核" }
  ],
  "report-handling": [
    { id: "report-handle-1", subject: "诈骗帖:线下交易诈骗", severity: "高", handler: "审核员-王", action: "删帖 + 封号", status: "处理中" },
    { id: "report-handle-2", subject: "辱骂评论举报 x3", severity: "中", handler: "审核员-李", action: "警告", status: "待处理" }
  ],
  "system-settings": [
    { id: "sys-beta-gate", key: "Private Beta Gate", stage: "真实", value: "强制开启", owner: "发布负责人", risk: "低", status: "已锁定" },
    { id: "sys-cloud-ai", key: "Cloud AI Provider", stage: "真实 API-ready", value: "DeepSeek env 配置后启用", owner: "AI 工程", risk: "中", status: "已启用" },
    { id: "sys-payment", key: "Payment Provider", stage: "范围排除", value: "本次不接真实支付", owner: "产品", risk: "低", status: "范围排除" }
  ],
  "release-check": [
    { id: "rc-website", area: "Website", check: "Opening 与 Beta Gate 保护", priority: "P0", state: "真实 API-ready", owner: "Website", status: "通过" },
    { id: "rc-ios", area: "iOS", check: "真机 Capture/Replay/AI 队列", priority: "P0", state: "真机待验收", owner: "iOS", status: "P1 跟进" },
    { id: "rc-api", area: "API", check: "Auth/Upload/Storage/AI/Admin 资源", priority: "P0", state: "真实 API-ready", owner: "API", status: "通过" },
    { id: "rc-admin", area: "Admin", check: "全模块真实资源覆盖与操作反馈", priority: "P0", state: "真实 API-ready", owner: "后台", status: "通过" },
    { id: "rc-payment", area: "Payment", check: "真实支付与会员扣费", priority: "N/A", state: "本次范围排除", owner: "产品", status: "范围排除" }
  ]
};

function parseAdminRow(id: string, dataJSON: string): Record<string, unknown> {
  try {
    const parsed = JSON.parse(dataJSON);
    return typeof parsed === "object" && parsed !== null
      ? { ...(parsed as Record<string, unknown>), id }
      : { id };
  } catch {
    return { id };
  }
}

function loadSchema(): string {
  return fs.readFileSync(new URL("../../schema.sql", import.meta.url), "utf8");
}

function postSelect(suffix: string): string {
  return `
    SELECT posts.id, posts.video_id, posts.title, posts.content, posts.category, posts.status, posts.moderation_state,
      posts.visibility, posts.location, posts.updated_at,
      users.id AS author_id, users.nickname AS author, profiles.avatar_path AS author_avatar_path,
      posts.created_at,
      (SELECT post_media.media_variant_id FROM post_media WHERE post_media.post_id = posts.id ORDER BY post_media.sort_order LIMIT 1) AS media_variant_id,
      (SELECT media_variants.variant FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
        WHERE post_media.post_id = posts.id ORDER BY post_media.sort_order LIMIT 1) AS media_variant,
      (SELECT media_variants.status FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
        WHERE post_media.post_id = posts.id ORDER BY post_media.sort_order LIMIT 1) AS media_status,
      (SELECT media_variants.container FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
        WHERE post_media.post_id = posts.id ORDER BY post_media.sort_order LIMIT 1) AS hls_container,
      (SELECT media_variants.storage_path FROM post_media JOIN media_variants ON media_variants.id = post_media.media_variant_id
        WHERE post_media.post_id = posts.id ORDER BY post_media.sort_order LIMIT 1) AS hls_storage_path,
      (SELECT media_variants.storage_path FROM media_variants
        WHERE media_variants.user_id = posts.user_id AND media_variants.video_id = posts.video_id
          AND media_variants.variant = 'proxy' LIMIT 1) AS proxy_storage_path,
      (SELECT media_variants.status FROM media_variants
        WHERE media_variants.user_id = posts.user_id AND media_variants.video_id = posts.video_id
          AND media_variants.variant = 'proxy' LIMIT 1) AS proxy_status,
      (SELECT COALESCE(json_group_array(json_object('id', topic_rows.id, 'slug', topic_rows.slug, 'displayName', topic_rows.display_name,
        'coverPath', topic_rows.cover_path, 'postCount', topic_rows.post_count)), '[]')
        FROM (SELECT topics.id, topics.slug, topics.display_name, topics.cover_path,
          (SELECT COUNT(*) FROM post_topics AS counts WHERE counts.topic_id = topics.id) AS post_count
          FROM post_topics JOIN topics ON topics.id = post_topics.topic_id
          WHERE post_topics.post_id = posts.id ORDER BY topics.display_name) AS topic_rows) AS topics_json,
      (SELECT COALESCE(json_group_array(json_object(
          'mediaAssetId', image_rows.media_asset_id,
          'sortOrder', image_rows.sort_order,
          'aspectRatio', image_rows.aspect_ratio,
          'thumbnailPath', image_rows.thumbnail_path,
          'variant', 'original'
        )), '[]')
        FROM (SELECT post_media.user_file_id AS media_asset_id, post_media.sort_order,
          post_media.aspect_ratio,
          CASE WHEN posts.visibility = 'private'
            THEN '/storage/images/' || post_media.user_file_id
            ELSE '/storage/images/' || post_media.user_file_id || '/public'
          END AS thumbnail_path
          FROM post_media
          WHERE post_media.post_id = posts.id AND post_media.user_file_id IS NOT NULL
          ORDER BY post_media.sort_order) AS image_rows) AS image_media_json,
      (SELECT COUNT(*) FROM post_likes WHERE post_likes.post_id = posts.id) AS like_count,
      (SELECT COUNT(*) FROM comments WHERE comments.post_id = posts.id) AS comment_count,
      (SELECT COUNT(*) FROM post_favorites WHERE post_favorites.post_id = posts.id) AS favorite_count,
      EXISTS(SELECT 1 FROM post_likes WHERE post_likes.post_id = posts.id AND post_likes.user_id = ?) AS liked_by_me,
      EXISTS(SELECT 1 FROM post_favorites WHERE post_favorites.post_id = posts.id AND post_favorites.user_id = ?) AS favorited_by_me,
      EXISTS(
        SELECT 1 FROM user_follows
        WHERE user_follows.follower_id = ?
          AND user_follows.following_id = posts.user_id
      ) AS following_author,
      EXISTS(
        SELECT 1 FROM video_covers
        WHERE video_covers.video_id = posts.video_id
      ) AS has_video_cover
    FROM posts
    JOIN users ON users.id = posts.user_id
    LEFT JOIN profiles ON profiles.user_id = users.id
    ${suffix}
  `;
}

function videoDTO(row: VideoRow) {
  return {
    id: row.id,
    title: row.title,
    courtName: row.court_name,
    duration: Number(row.duration_seconds),
    status: row.status,
    sizeBytes: Number(row.size_bytes),
    createdAt: row.created_at
  };
}

function postDTO(row: PostRow) {
  const hasHLS = row.video_id && row.media_status === "ready" && row.hls_container === "m3u8"
    && Boolean(row.hls_storage_path);
  const hasProxy = row.video_id && row.proxy_status === "ready" && Boolean(row.proxy_storage_path);
  const hlsPlaybackPath = hasHLS ? `/videos/${row.video_id}/hls/master.m3u8` : null;
  const proxyPlaybackPath = hasProxy ? `/videos/${row.video_id}/file/public` : null;
  return {
    id: row.id,
    videoId: row.video_id,
    title: row.title,
    content: row.content,
    category: row.category,
    status: row.status,
    moderationState: row.moderation_state,
    visibility: row.visibility,
    location: row.location,
    locationName: row.location,
    authorId: row.author_id,
    author: row.author,
    likes: Number(row.like_count),
    comments: Number(row.comment_count),
    favorites: Number(row.favorite_count),
    liked: Boolean(row.liked_by_me),
    favorited: Boolean(row.favorited_by_me),
    createdAt: row.created_at,
    updatedAt: row.updated_at || row.created_at,
    badge: "Kwils 球友",
    sportTag: row.category.toUpperCase(),
    followingAuthor: Boolean(row.following_author),
    hasVideoCover: Boolean(row.has_video_cover),
    videoCoverPath: row.video_id && row.has_video_cover ? `/videos/${row.video_id}/cover` : null,
    videoPlaybackPath: hlsPlaybackPath ?? proxyPlaybackPath,
    hlsPlaybackPath,
    proxyPlaybackPath,
    media: parseJSON(row.image_media_json) ?? [],
    contentTypeRaw: row.category,
    mediaVariantId: row.media_variant_id,
    mediaVariant: row.media_variant,
    mediaStatus: row.media_status,
    topics: parseJSON(row.topics_json) ?? [],
    authorAvatarPath: row.author_avatar_path,
    isSeedData: false
  };
}

function normalizeTopics(values: string[]): string[] {
  const seen = new Set<string>();
  const result: string[] = [];
  for (const value of values) {
    const displayName = value.trim().replace(/^#+/, "").slice(0, 40);
    const key = displayName.toLowerCase();
    if (!displayName || seen.has(key)) continue;
    seen.add(key);
    result.push(displayName);
    if (result.length === 10) break;
  }
  return result;
}

function topicSlug(value: string): string {
  const normalized = value.toLowerCase().normalize("NFKC").replace(/\s+/g, "-")
    .replace(/[^\p{L}\p{N}_-]/gu, "").slice(0, 64);
  return normalized || `topic-${createHash("sha256").update(value).digest("hex").slice(0, 12)}`;
}

function topicDTO(row: Record<string, unknown>) {
  return {
    id: row.id,
    slug: row.slug,
    displayName: row.display_name,
    coverPath: row.cover_path,
    postCount: Number(row.post_count)
  };
}

function commentDTO(row: CommentRow) {
  return {
    id: row.id,
    postID: row.post_id,
    author: row.author,
    content: row.content,
    createdAt: row.created_at,
    isSeedData: false
  };
}

type CommunityUserRow = {
  id: string;
  nickname: string;
  created_at: string;
  post_count: number;
  is_following: number;
};

function communityUserDTO(row: CommunityUserRow) {
  return {
    id: row.id,
    nickname: row.nickname,
    postCount: Number(row.post_count),
    isFollowing: Boolean(row.is_following),
    createdAt: row.created_at
  };
}

function aiJobDTO(row: AIJobRow, events: AIJobEventRow[]) {
  return {
    id: row.id,
    userId: row.user_id,
    videoId: row.video_id,
    kind: row.kind,
    status: row.status,
    input: parseJSON(row.input_json),
    result: row.result_json ? parseJSON(row.result_json) : null,
    errorMessage: row.error_message,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    resultCreatedAt: row.result_created_at,
    statusHistory: events.map((event) => ({
      id: event.id,
      jobId: event.job_id,
      status: event.status,
      message: event.message,
      createdAt: event.created_at
    }))
  };
}

function parseJSON(value: string): unknown {
  try {
    return JSON.parse(value);
  } catch {
    return null;
  }
}

function parseStringArray(value: string): string[] {
  const decoded = parseJSON(value);
  return Array.isArray(decoded) ? decoded.filter((item): item is string => typeof item === "string") : [];
}

function userStatusLabel(value: string): string {
  return value === "banned" ? "已封禁" : value === "pending" ? "待审核" : "正常";
}

function userStatusValue(value: string): string {
  return value === "已封禁" ? "banned" : value === "待审核" ? "pending" : "active";
}

function postStatusLabel(value: string): string {
  return value === "hidden" ? "已隐藏" : value === "draft" ? "草稿" : "已发布";
}

function postStatusValue(value: string): string {
  return value === "已隐藏" ? "hidden" : value === "草稿" ? "draft" : "published";
}

function arenaPostStatusValue(value: string): string {
  if (value === "已下架") return "hidden";
  if (value === "待审核" || value === "草稿") return "draft";
  return "published";
}

function recordingStatusLabel(value: string): string {
  if (value === "failed") return "失败";
  if (value === "processing") return "处理中";
  return "已完成";
}

function recordingStatusValue(value: string): string {
  if (value === "失败") return "failed";
  if (value === "处理中") return "processing";
  if (value === "上传失败") return "failed";
  if (value === "上传中") return "processing";
  return "uploaded";
}

function highlightStatusLabel(value: string): string {
  if (value === "exported") return "已生成";
  if (value === "failed") return "导出失败";
  if (value === "published") return "已发布";
  if (value === "hidden") return "已下架";
  if (value === "review") return "待复核";
  return value || "待复核";
}

function highlightStatusValue(value: string): string {
  if (value === "已发布") return "published";
  if (value === "已下架") return "hidden";
  if (value === "导出失败") return "failed";
  if (value === "待复核") return "review";
  return "exported";
}

function durationLabel(seconds: number): string {
  const total = Math.max(0, Math.round(seconds));
  return `${String(Math.floor(total / 60)).padStart(2, "0")}:${String(total % 60).padStart(2, "0")}`;
}

function sizeLabel(bytes: number): string {
  const mb = bytes / 1048576;
  return mb >= 1024 ? `${(mb / 1024).toFixed(1)}GB` : `${Math.round(mb)}MB`;
}

function aiJobProgress(status: string): number {
  if (status === "completed") return 100;
  if (status === "processing" || status === "running") return 60;
  return 0;
}

function aiJobStatusLabel(value: string): string {
  if (value === "completed") return "已完成";
  if (value === "processing" || value === "running") return "处理中";
  if (value === "failed") return "失败";
  if (value === "cancelled") return "已取消";
  return "排队中";
}

function aiJobStatusValue(value: string): string {
  if (value === "已完成") return "completed";
  if (value === "处理中") return "processing";
  if (value === "失败") return "failed";
  if (value === "已取消") return "cancelled";
  return "queued";
}

function venueStatusLabel(value: string): string {
  return value === "closed" ? "停用" : "营业中";
}

function venueStatusValue(value: string): string {
  return value === "停用" ? "closed" : "open";
}

function deviceStatusLabel(value: string): string {
  if (value === "offline") return "离线";
  if (value === "maintenance") return "维护中";
  return "在线";
}

function deviceStatusValue(value: string): string {
  if (value === "离线") return "offline";
  if (value === "维护中") return "maintenance";
  return "online";
}
