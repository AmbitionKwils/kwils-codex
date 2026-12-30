PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  account_number TEXT UNIQUE
    CHECK (account_number IS NULL OR (length(account_number) = 8 AND account_number NOT GLOB '*[^0-9]*')),
  email TEXT UNIQUE COLLATE NOCASE,
  password_hash TEXT NOT NULL,
  nickname TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TEXT NOT NULL
) STRICT;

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

CREATE TABLE IF NOT EXISTS videos (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  court_name TEXT NOT NULL,
  duration_seconds REAL NOT NULL DEFAULT 0,
  storage_filename TEXT NOT NULL UNIQUE,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'uploaded',
  visibility TEXT NOT NULL DEFAULT 'visible',
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS video_covers (
  video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE,
  storage_filename TEXT NOT NULL UNIQUE,
  mime_type TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS posts (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  video_id TEXT REFERENCES videos(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  content TEXT NOT NULL,
  category TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'published',
  moderation_state TEXT NOT NULL DEFAULT 'visible' CHECK (moderation_state IN ('pending', 'visible', 'limited', 'removed')),
  visibility TEXT NOT NULL DEFAULT 'public' CHECK (visibility IN ('private', 'unlisted', 'public')),
  location TEXT,
  deleted_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS media_variants (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  video_id TEXT NOT NULL REFERENCES videos(id) ON DELETE CASCADE,
  source_asset_id TEXT,
  source_session_id TEXT,
  source_highlight_id TEXT,
  variant TEXT NOT NULL CHECK (variant IN ('original', 'highlight', 'proxy', 'thumbnail', 'poster', 'community_playback', 'export')),
  status TEXT NOT NULL CHECK (status IN ('queued', 'processing', 'ready', 'failed')),
  storage_path TEXT,
  mime_type TEXT,
  container TEXT,
  size_bytes INTEGER NOT NULL DEFAULT 0,
  checksum_sha256 TEXT,
  duration_seconds REAL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(user_id, video_id, variant)
) STRICT;

CREATE TABLE IF NOT EXISTS media_processing_jobs (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  video_id TEXT NOT NULL REFERENCES videos(id) ON DELETE CASCADE,
  variant_id TEXT REFERENCES media_variants(id) ON DELETE SET NULL,
  stage TEXT NOT NULL CHECK (stage IN ('validate', 'transcode', 'thumbnail', 'poster', 'playback_rendition', 'ready')),
  status TEXT NOT NULL CHECK (status IN ('queued', 'running', 'completed', 'failed')),
  error_code TEXT,
  idempotency_key TEXT,
  job_type TEXT NOT NULL DEFAULT 'community_transcode',
  processor_version TEXT NOT NULL DEFAULT 'unassigned',
  progress REAL NOT NULL DEFAULT 0,
  retry_count INTEGER NOT NULL DEFAULT 0,
  started_at TEXT,
  completed_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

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

CREATE TABLE IF NOT EXISTS topics (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE COLLATE NOCASE,
  display_name TEXT NOT NULL,
  cover_path TEXT,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS post_topics (
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  topic_id TEXT NOT NULL REFERENCES topics(id) ON DELETE CASCADE,
  PRIMARY KEY (post_id, topic_id)
) STRICT;

CREATE TABLE IF NOT EXISTS community_events (
  event_id TEXT PRIMARY KEY,
  post_id TEXT REFERENCES posts(id) ON DELETE SET NULL,
  user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  event_type TEXT NOT NULL,
  occurred_at TEXT NOT NULL,
  context_json TEXT NOT NULL DEFAULT '{}',
  received_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS community_reports (
  id TEXT PRIMARY KEY,
  reporter_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  reason TEXT NOT NULL CHECK (reason IN ('spam', 'harassment', 'unsafe', 'copyright', 'other')),
  detail TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'reviewing', 'resolved', 'dismissed')),
  created_at TEXT NOT NULL,
  UNIQUE(reporter_id, post_id, reason)
) STRICT;

CREATE TABLE IF NOT EXISTS user_blocks (
  blocker_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  blocked_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  PRIMARY KEY (blocker_id, blocked_id),
  CHECK (blocker_id <> blocked_id)
) STRICT;

CREATE TABLE IF NOT EXISTS hidden_posts (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  PRIMARY KEY (user_id, post_id)
) STRICT;

CREATE TABLE IF NOT EXISTS post_media (
  id TEXT PRIMARY KEY,
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  media_asset_id TEXT REFERENCES media_assets(id) ON DELETE SET NULL,
  user_file_id TEXT REFERENCES user_files(id) ON DELETE SET NULL,
  video_id TEXT REFERENCES videos(id) ON DELETE SET NULL,
  media_variant_id TEXT REFERENCES media_variants(id) ON DELETE SET NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  aspect_ratio REAL NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS post_likes (
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  PRIMARY KEY (post_id, user_id)
) STRICT;

CREATE TABLE IF NOT EXISTS post_favorites (
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  PRIMARY KEY (post_id, user_id)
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

CREATE TABLE IF NOT EXISTS user_follows (
  follower_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  following_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL,
  PRIMARY KEY (follower_id, following_id),
  CHECK (follower_id <> following_id)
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
  visibility TEXT NOT NULL DEFAULT 'private' CHECK (visibility IN ('private', 'unlisted', 'public')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS comments (
  id TEXT PRIMARY KEY,
  post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  content TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS videos_user_created_idx ON videos(user_id, created_at DESC);

-- 云空间通用文件(图片等),与 videos 共同计入每用户配额
CREATE TABLE IF NOT EXISTS user_files (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind TEXT NOT NULL DEFAULT 'image',
  title TEXT NOT NULL,
  storage_filename TEXT NOT NULL UNIQUE,
  mime_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS user_files_user_created_idx ON user_files(user_id, created_at DESC);

-- 直播中继:每用户专属推流密钥(推到 rtmp://host/live/<stream_key>)
CREATE TABLE IF NOT EXISTS live_stream_keys (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  stream_key TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL
) STRICT;

-- 直播中继:转推目标(抖音/B站等平台的推流地址+密钥,服务器代为转推)
CREATE TABLE IF NOT EXISTS live_restream_targets (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform TEXT NOT NULL,
  server TEXT NOT NULL,
  stream_key TEXT NOT NULL,
  enabled INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (user_id, platform)
) STRICT;
CREATE INDEX IF NOT EXISTS posts_created_idx ON posts(created_at DESC);
CREATE INDEX IF NOT EXISTS post_topics_topic_idx ON post_topics(topic_id, post_id);
CREATE INDEX IF NOT EXISTS community_events_post_time_idx ON community_events(post_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS community_reports_status_idx ON community_reports(status, created_at ASC);
CREATE INDEX IF NOT EXISTS comments_post_created_idx ON comments(post_id, created_at ASC);
CREATE INDEX IF NOT EXISTS post_favorites_user_created_idx ON post_favorites(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS user_follows_follower_idx ON user_follows(follower_id, created_at DESC);
CREATE INDEX IF NOT EXISTS user_follows_following_idx ON user_follows(following_id, created_at DESC);

CREATE TABLE IF NOT EXISTS ai_jobs (
  id TEXT PRIMARY KEY,
  user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  video_id TEXT REFERENCES videos(id) ON DELETE SET NULL,
  kind TEXT NOT NULL,
  status TEXT NOT NULL,
  input_json TEXT NOT NULL,
  error_message TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS ai_results (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES ai_jobs(id) ON DELETE CASCADE,
  result_json TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS ai_job_events (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES ai_jobs(id) ON DELETE CASCADE,
  status TEXT NOT NULL,
  message TEXT,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS cloud_coach_monthly_usage (
  month TEXT PRIMARY KEY,
  used_cents INTEGER NOT NULL DEFAULT 0 CHECK (used_cents >= 0),
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS cloud_coach_amd_daily_usage (
  day TEXT PRIMARY KEY,
  used_pts INTEGER NOT NULL DEFAULT 0 CHECK (used_pts >= 0),
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS cloud_coach_adaption_usage (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  used_credits INTEGER NOT NULL DEFAULT 0 CHECK (used_credits >= 0),
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS cloud_coach_cache (
  cache_key TEXT PRIMARY KEY,
  result_json TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS ai_job_events_job_created_idx ON ai_job_events(job_id, created_at ASC);

-- Admin AI Provider 配置:只保存非敏感元数据、脱敏 key 和 secret 引用。
-- 未配置 KWILS_AI_PROVIDER_SECRET_KEY 时,key 只会进入 kms-pending 元数据引用;
-- 配置后使用服务端本地 AES-GCM 加密引用。生产长期建议接 KMS/Secret Manager。
CREATE TABLE IF NOT EXISTS ai_providers (
  provider_id TEXT PRIMARY KEY,
  provider_name TEXT NOT NULL,
  type TEXT NOT NULL,
  base_url TEXT NOT NULL DEFAULT '',
  api_key_masked TEXT NOT NULL DEFAULT '',
  api_key_ref TEXT NOT NULL DEFAULT '',
  default_model TEXT NOT NULL DEFAULT '',
  fallback_model TEXT NOT NULL DEFAULT '',
  fallback_priority INTEGER NOT NULL DEFAULT 100,
  available_models_json TEXT NOT NULL DEFAULT '[]',
  temperature REAL NOT NULL DEFAULT 0.2,
  max_tokens INTEGER NOT NULL DEFAULT 4096,
  supports_tool_calling INTEGER NOT NULL DEFAULT 0,
  supports_vision INTEGER NOT NULL DEFAULT 0,
  supports_file_upload INTEGER NOT NULL DEFAULT 0,
  supports_json_mode INTEGER NOT NULL DEFAULT 0,
  enabled INTEGER NOT NULL DEFAULT 0,
  is_default INTEGER NOT NULL DEFAULT 0,
  custom INTEGER NOT NULL DEFAULT 0,
  last_test_status TEXT NOT NULL DEFAULT '',
  last_tested_at TEXT NOT NULL DEFAULT '',
  last_test_latency_ms INTEGER,
  last_test_model_count INTEGER NOT NULL DEFAULT 0,
  last_test_message TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS ai_provider_audit_logs (
  id TEXT PRIMARY KEY,
  at TEXT NOT NULL,
  actor TEXT NOT NULL,
  action TEXT NOT NULL,
  provider_id TEXT NOT NULL,
  provider_name TEXT NOT NULL,
  changed_fields_json TEXT NOT NULL DEFAULT '[]',
  result TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT ''
) STRICT;

CREATE INDEX IF NOT EXISTS idx_ai_provider_audit_provider_at
  ON ai_provider_audit_logs (provider_id, at);

CREATE TABLE IF NOT EXISTS venues (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  city TEXT NOT NULL,
  courts INTEGER NOT NULL DEFAULT 0,
  active_users INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'open',
  created_at TEXT NOT NULL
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

CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,
  venue_id TEXT REFERENCES venues(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'camera',
  model TEXT,
  firmware_version TEXT,
  battery_percent INTEGER,
  temperature_celsius REAL,
  storage_percent INTEGER,
  network_quality TEXT NOT NULL DEFAULT 'good',
  status TEXT NOT NULL DEFAULT 'online',
  capabilities_json TEXT NOT NULL DEFAULT '[]',
  updated_at TEXT NOT NULL
) STRICT;

-- Account ownership is separate from LAN discovery and the venue device catalog.
CREATE TABLE IF NOT EXISTS device_bindings (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'owner',
  paired_at TEXT NOT NULL,
  last_seen_at TEXT,
  status TEXT NOT NULL CHECK (status IN ('unpaired', 'pairing', 'paired', 'revoked', 'offline')),
  nickname TEXT NOT NULL DEFAULT '',
  UNIQUE(user_id, device_id)
) STRICT;

CREATE TABLE IF NOT EXISTS device_pairing_challenges (
  id TEXT PRIMARY KEY,
  device_id TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  code_hash TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  consumed_at TEXT,
  created_at TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS device_bindings_user_idx ON device_bindings(user_id, paired_at DESC);
CREATE INDEX IF NOT EXISTS device_pairing_challenges_device_idx ON device_pairing_challenges(device_id, created_at DESC);

CREATE TABLE IF NOT EXISTS user_sport_profiles (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  primary_sport TEXT NOT NULL DEFAULT 'badminton',
  preferred_hand TEXT,
  skill_level TEXT,
  home_city TEXT,
  training_goal TEXT,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS privacy_preferences (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  default_recording_visibility TEXT NOT NULL DEFAULT 'private' CHECK (default_recording_visibility IN ('private', 'unlisted', 'public')),
  auto_cloud_upload INTEGER NOT NULL DEFAULT 0 CHECK (auto_cloud_upload IN (0, 1)),
  allow_analysis INTEGER NOT NULL DEFAULT 0 CHECK (allow_analysis IN (0, 1)),
  allow_community_reuse INTEGER NOT NULL DEFAULT 0 CHECK (allow_community_reuse IN (0, 1)),
  location_sharing INTEGER NOT NULL DEFAULT 0 CHECK (location_sharing IN (0, 1)),
  analytics_consent INTEGER NOT NULL DEFAULT 0 CHECK (analytics_consent IN (0, 1)),
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS account_deletion_jobs (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  state TEXT NOT NULL CHECK (state IN ('pending', 'cleaning', 'completed', 'failed')),
  error_message TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS data_export_jobs (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  scopes_json TEXT NOT NULL,
  state TEXT NOT NULL CHECK (state IN ('queued', 'preparing', 'ready', 'failed', 'not_implemented')),
  download_path TEXT,
  error_message TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS video_segments (
  id TEXT PRIMARY KEY,
  video_id TEXT REFERENCES videos(id) ON DELETE CASCADE,
  job_id TEXT REFERENCES ai_jobs(id) ON DELETE SET NULL,
  segment_type TEXT NOT NULL,
  start_seconds REAL NOT NULL,
  duration_seconds REAL NOT NULL,
  confidence REAL,
  labels_json TEXT NOT NULL DEFAULT '[]',
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS highlight_clips (
  id TEXT PRIMARY KEY,
  video_id TEXT REFERENCES videos(id) ON DELETE CASCADE,
  job_id TEXT REFERENCES ai_jobs(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  duration_seconds REAL NOT NULL,
  storage_filename TEXT,
  cover_filename TEXT,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS highlights (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  recording_session_id TEXT REFERENCES recording_sessions(id) ON DELETE SET NULL,
  media_asset_id TEXT REFERENCES media_assets(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'ready',
  visibility TEXT NOT NULL DEFAULT 'private' CHECK (visibility IN ('private', 'unlisted', 'public')),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

-- Kwils 媒体系统:App 同步上来的媒体实体(后台聚合读取的真实数据源)。
CREATE TABLE IF NOT EXISTS media_assets (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  court_name TEXT NOT NULL DEFAULT '',
  duration_seconds REAL NOT NULL DEFAULT 0,
  resolution TEXT,
  frame_rate INTEGER,
  session_state TEXT,
  camera_slot_ids TEXT,
  active_slot_id TEXT,
  capture_mode TEXT,
  failure_reason TEXT,
  visibility TEXT NOT NULL DEFAULT 'private' CHECK (visibility IN ('private', 'unlisted', 'public')),
  byte_size INTEGER NOT NULL DEFAULT 0,
  upload_state TEXT NOT NULL DEFAULT 'pending',
  ai_state TEXT,
  highlight_count INTEGER NOT NULL DEFAULT 0,
  remote_video_id TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS media_ai_jobs (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  asset_id TEXT,
  provider_id TEXT,
  model_name TEXT,
  executed_locally INTEGER NOT NULL DEFAULT 0,
  state TEXT NOT NULL,
  progress REAL NOT NULL DEFAULT 0,
  cost_estimate REAL NOT NULL DEFAULT 0,
  retry_count INTEGER NOT NULL DEFAULT 0,
  error TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS media_export_tasks (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  timeline_name TEXT NOT NULL DEFAULT '',
  preset TEXT NOT NULL DEFAULT '',
  aspect_ratio TEXT NOT NULL DEFAULT '16:9',
  state TEXT NOT NULL,
  progress REAL NOT NULL DEFAULT 0,
  output_size_bytes INTEGER,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE IF NOT EXISTS media_audit (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  at TEXT NOT NULL,
  actor TEXT NOT NULL,
  action TEXT NOT NULL,
  subject_type TEXT NOT NULL,
  subject_id TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT ''
) STRICT;

CREATE TABLE IF NOT EXISTS media_upload_sessions (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  file_name TEXT NOT NULL,
  total_bytes INTEGER NOT NULL,
  part_size INTEGER NOT NULL,
  mime_type TEXT NOT NULL DEFAULT 'video/mp4',
  title TEXT NOT NULL DEFAULT '',
  court_name TEXT NOT NULL DEFAULT '',
  duration_seconds REAL NOT NULL DEFAULT 0,
  asset_id TEXT,
  content_identifier TEXT,
  checksum_sha256 TEXT,
  created_at TEXT NOT NULL
) STRICT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_media_upload_asset_active
  ON media_upload_sessions (user_id, asset_id) WHERE asset_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS media_upload_terminations (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  state TEXT NOT NULL CHECK (state IN ('aborted', 'completed')),
  video_id TEXT,
  terminated_at TEXT NOT NULL
) STRICT;

-- 媒体发布证据归档:把 Admin「发布证据(可操作)」工作台脱敏后的证据落到真实后端,
-- 不再只存浏览器 localStorage。归档是运维级操作,不绑定终端用户,故无 user FK。
-- evidence_text 在服务端再次脱敏后入库,保证 token/API key 不被存档。
CREATE TABLE IF NOT EXISTS media_release_evidence (
  id TEXT PRIMARY KEY,
  archived_at TEXT NOT NULL,
  operator TEXT NOT NULL DEFAULT '',
  environment TEXT NOT NULL DEFAULT '',
  conclusion TEXT NOT NULL,
  ready INTEGER NOT NULL DEFAULT 0,
  blocker_count INTEGER NOT NULL DEFAULT 0,
  warning_count INTEGER NOT NULL DEFAULT 0,
  evidence_text TEXT NOT NULL,
  summary_json TEXT NOT NULL DEFAULT '{}',
  -- 审批/签字:发布经理对归档证据做正式接受/退回,形成 beta 门禁前可审计闭环。
  -- 这里保留"最新一次"审批快照;完整审批历史见 media_release_evidence_reviews。
  reviewer TEXT NOT NULL DEFAULT '',
  review_decision TEXT NOT NULL DEFAULT 'pending',
  review_note TEXT NOT NULL DEFAULT '',
  reviewed_at TEXT NOT NULL DEFAULT ''
) STRICT;

-- 发布证据审批历史(审计):每次审批追加一条,永不覆盖,供 RC 追责。
CREATE TABLE IF NOT EXISTS media_release_evidence_reviews (
  id TEXT PRIMARY KEY,
  evidence_id TEXT NOT NULL,
  reviewer TEXT NOT NULL DEFAULT '',
  decision TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS idx_release_reviews_evidence
  ON media_release_evidence_reviews (evidence_id, created_at);

-- Release Check 单项状态审计历史(append-only):每次改单项状态/证据追加一条,永不覆盖。
-- 单项最新状态仍存在通用 admin_resource_rows(slug='release-check'),此处只记审计轨迹。
CREATE TABLE IF NOT EXISTS release_check_history (
  id TEXT PRIMARY KEY,
  item_id TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT '',
  severity TEXT NOT NULL DEFAULT '',
  owner TEXT NOT NULL DEFAULT '',
  evidence TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  updated_by TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
) STRICT;

CREATE INDEX IF NOT EXISTS idx_release_check_history_item
  ON release_check_history (item_id, created_at);

-- 后台 RC 模块的通用资源行。对已有业务表(users/posts/videos/ai_jobs/venues/devices)
-- 仍优先读取业务表;没有独立业务表的发布验收模块落到这里,保证 Admin PATCH
-- 不是纯前端 mock,而是可审计、可持久化的 SQLite 状态。
CREATE TABLE IF NOT EXISTS admin_resource_rows (
  slug TEXT NOT NULL,
  id TEXT NOT NULL,
  data_json TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (slug, id)
) STRICT;
