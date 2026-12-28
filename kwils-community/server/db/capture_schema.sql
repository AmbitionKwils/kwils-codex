-- Kwils Capture 系统数据模型(SQLite/Postgres 兼容草案)
-- 现有 server 用 node:sqlite;上线可迁移到 Postgres。

CREATE TABLE IF NOT EXISTS venues (
  id TEXT PRIMARY KEY, name TEXT NOT NULL, city TEXT, created_at TEXT NOT NULL);

CREATE TABLE IF NOT EXISTS courts (
  id TEXT PRIMARY KEY, venue_id TEXT REFERENCES venues(id),
  number TEXT NOT NULL, surface TEXT, created_at TEXT NOT NULL);

CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id),
  kind TEXT, model TEXT, last_seen TEXT);

CREATE TABLE IF NOT EXISTS camera_devices (
  id TEXT PRIMARY KEY, user_id TEXT, court_id TEXT REFERENCES courts(id),
  name TEXT, role TEXT, status TEXT,           -- online/offline/low_battery/weak_net/storage_low/syncing/synced
  battery INTEGER, network_strength INTEGER, storage_remaining_mb INTEGER,
  latency_ms INTEGER, is_primary INTEGER DEFAULT 0,
  angle REAL, coverage_polygon TEXT, updated_at TEXT);

CREATE TABLE IF NOT EXISTS court_templates (
  id TEXT PRIMARY KEY, venue_name TEXT, court_number TEXT,
  corners TEXT, boundary_lines TEXT, confidence REAL, camera_id TEXT,
  created_at TEXT, updated_at TEXT);

CREATE TABLE IF NOT EXISTS recordings (
  id TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id),
  title TEXT, venue_name TEXT, court_number TEXT, mode TEXT,   -- record/highlight/training/match/live
  start_time TEXT, end_time TEXT, duration REAL,
  resolution TEXT, fps INTEGER, file_size INTEGER, storage_type TEXT,  -- local/cloud
  camera_count INTEGER DEFAULT 1, highlight_count INTEGER DEFAULT 0,
  processing_status TEXT,        -- saved/syncing/processing/replay_ready
  cloud_status TEXT, created_at TEXT NOT NULL);

CREATE TABLE IF NOT EXISTS recording_files (
  id TEXT PRIMARY KEY, recording_id TEXT REFERENCES recordings(id),
  camera_id TEXT, role TEXT, uri TEXT, thumbnail_uri TEXT, bytes INTEGER, kind TEXT); -- raw/cover/replay/clip

CREATE TABLE IF NOT EXISTS highlights (
  id TEXT PRIMARY KEY, recording_id TEXT REFERENCES recordings(id),
  timestamp REAL, pre_roll INTEGER DEFAULT 8, post_roll INTEGER DEFAULT 12,
  type TEXT, note TEXT, user_marked INTEGER DEFAULT 1, ai_recommended INTEGER DEFAULT 0,
  clip_uri TEXT, created_at TEXT);

CREATE TABLE IF NOT EXISTS matches (
  id TEXT PRIMARY KEY, recording_id TEXT REFERENCES recordings(id),
  match_type TEXT, players TEXT, teams TEXT, current_game INTEGER,
  score TEXT, serve_side TEXT, game_results TEXT, created_at TEXT);

CREATE TABLE IF NOT EXISTS match_score_events (
  id TEXT PRIMARY KEY, match_id TEXT REFERENCES matches(id),
  game INTEGER, side TEXT, score_a INTEGER, score_b INTEGER, serve_side TEXT, at TEXT);

CREATE TABLE IF NOT EXISTS training_sessions (
  id TEXT PRIMARY KEY, recording_id TEXT REFERENCES recordings(id),
  drill_type TEXT, start_time TEXT, end_time TEXT,
  tags TEXT, notes TEXT, coach_comments TEXT, slow_motion_marks TEXT, stroke_marks TEXT);

CREATE TABLE IF NOT EXISTS ai_jobs (
  id TEXT PRIMARY KEY, recording_id TEXT, kind TEXT,   -- court/player/shuttle/highlight/rally
  status TEXT, progress REAL, result TEXT, created_at TEXT, updated_at TEXT);

CREATE TABLE IF NOT EXISTS replay_jobs (
  id TEXT PRIMARY KEY, recording_id TEXT, status TEXT, step TEXT, progress REAL,
  rallies INTEGER, highlights INTEGER, clip_uri TEXT, created_at TEXT, updated_at TEXT);

CREATE TABLE IF NOT EXISTS model_versions (
  id TEXT PRIMARY KEY, name TEXT, task TEXT, version TEXT, format TEXT,
  metrics TEXT, uri TEXT, created_at TEXT);

CREATE TABLE IF NOT EXISTS datasets (
  id TEXT PRIMARY KEY, name TEXT, source_type TEXT,  -- public/self/app
  license TEXT, commercial_ok INTEGER, frame_count INTEGER, created_at TEXT);

CREATE TABLE IF NOT EXISTS annotations (
  id TEXT PRIMARY KEY, dataset_id TEXT REFERENCES datasets(id),
  kind TEXT, payload TEXT, annotator TEXT, created_at TEXT);
