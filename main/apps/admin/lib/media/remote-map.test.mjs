import assert from "node:assert/strict";
import test from "node:test";

import {
  JOB_ACTION_UNAVAILABLE_MESSAGE,
  jobActionAvailability,
  mapAssetRow,
  mapJobRow,
  mapRecordingFromAsset,
  resolveList,
} from "./remote-map.mjs";

test("remote media mapper preserves real recording metadata instead of defaulting to 1080p", () => {
  const asset = mapAssetRow({
    id: "asset-2160",
    title: "4K 多机位训练",
    court_name: "青岛羽羽中心 · 8号场",
    user_id: "u1",
    owner_nickname: "球友A",
    duration_seconds: 366,
    resolution: "2160p",
    frame_rate: 60,
    session_state: "failed",
    camera_slot_ids: "[\"wide\",\"tele\"]",
    active_slot_id: "tele",
    capture_mode: "match",
    failure_reason: "网络中断,等待续传",
    byte_size: 42_000,
    upload_state: "failed",
    ai_state: "waiting_retry",
    highlight_count: 3,
    remote_video_id: "remote-video-2160",
    created_at: "2026-06-20T07:00:00.000Z",
  });

  const recording = mapRecordingFromAsset(asset);

  assert.equal(recording.resolution, "2160p");
  assert.equal(recording.frameRate, 60);
  assert.equal(recording.sessionState, "failed");
  assert.deepEqual(recording.cameraSlotIds, ["wide", "tele"]);
  assert.equal(recording.activeSlotId, "tele");
  assert.equal(recording.captureMode, "match");
  assert.equal(recording.failureReason, "网络中断,等待续传");
  // remoteVideoId 是 App/Node 判断"该素材是否真的已上传到云端"的依据(Field QA 的
  // 「上传可见」checklist 项),之前 mapAssetRow/mapRecordingFromAsset 都会静默丢弃它,
  // admin 页面因此永远看不到——契约审计发现并修复,这里锁定回归。
  assert.equal(asset.remoteVideoId, "remote-video-2160");
  assert.equal(recording.remoteVideoId, "remote-video-2160");
});

test("remote media mapper honestly reports a missing remoteVideoId as null, not undefined or a guess", () => {
  const asset = mapAssetRow({
    id: "asset-local-only",
    title: "本机未上传",
    court_name: "青岛羽羽中心",
    user_id: "u1",
    duration_seconds: 60,
    byte_size: 1_000,
    upload_state: "pending",
    highlight_count: 0,
    remote_video_id: null,
    created_at: "2026-06-20T07:00:00.000Z",
  });
  assert.equal(asset.remoteVideoId, null);
  assert.equal(mapRecordingFromAsset(asset).remoteVideoId, null);
});

test("remote media mapper marks live data and fallback data honestly", () => {
  const mapped = resolveList(
    {
      jobs: [{
        id: "job-1",
        type: "shuttle_track",
        asset_id: "asset-1",
        asset_title: "训练录像",
        user_id: "u1",
        owner_nickname: "球友A",
        provider_id: "deepseek",
        model_name: "kwils-shuttle-v0.1",
        executed_locally: 0,
        state: "failed",
        progress: 0.4,
        cost_estimate: 0.03,
        retry_count: 1,
        error: "模型超时",
        created_at: "2026-06-20T07:00:00.000Z",
      }],
    },
    "jobs",
    mapJobRow,
    [],
  );

  assert.equal(mapped.live, true);
  assert.equal(mapped.rows[0].typeLabel, "羽球追踪");
  assert.equal(mapped.rows[0].assetTitle, "训练录像");
  assert.equal(mapped.rows[0].executedLocally, false);
  assert.deepEqual(jobActionAvailability(mapped.rows[0].state), { canRetry: true, canCancel: false });

  const mockRows = [{ id: "mock-job" }];
  assert.deepEqual(resolveList(null, "jobs", mapJobRow, mockRows), { live: false, rows: mockRows });
});

test("remote job operations expose explicit unavailable copy for fallback mode", () => {
  assert.match(JOB_ACTION_UNAVAILABLE_MESSAGE, /后台未连接真实媒体后端/);
  assert.deepEqual(jobActionAvailability("processing"), { canRetry: false, canCancel: true });
  assert.deepEqual(jobActionAvailability("completed"), { canRetry: false, canCancel: false });
});
