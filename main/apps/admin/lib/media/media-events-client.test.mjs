import assert from "node:assert/strict";
import test from "node:test";

import {
  initialLiveState,
  reduceMediaEvent,
  onOpen,
  onError,
  onUnavailable,
  onRefreshed,
  bannerCopy,
} from "./media-events-client.mjs";

test("heartbeat 事件标记为 live,不累加待更新", () => {
  const s = reduceMediaEvent(initialLiveState, { type: "heartbeat", at: "2026-06-21T00:00:00Z" });
  assert.equal(s.status, "live");
  assert.equal(s.pendingUpdates, 0);
});

test("job/asset 更新事件累加待更新计数并置 live", () => {
  let s = initialLiveState;
  s = reduceMediaEvent(s, { type: "media_ai_job.updated", data: { id: "j1" }, at: "t1" });
  s = reduceMediaEvent(s, { type: "media_asset.updated", data: {}, at: "t2" });
  assert.equal(s.pendingUpdates, 2);
  assert.equal(s.status, "live");
  assert.equal(s.lastType, "media_asset.updated");
  assert.equal(s.lastAt, "t2");
});

test("未知事件 / 非法 payload 不改变状态", () => {
  assert.deepEqual(reduceMediaEvent(initialLiveState, { type: "noise" }), initialLiveState);
  assert.deepEqual(reduceMediaEvent(initialLiveState, null), initialLiveState);
  assert.deepEqual(reduceMediaEvent(initialLiveState, {}), initialLiveState);
});

test("连接/断线/不可用/刷新状态转移", () => {
  assert.equal(onOpen(initialLiveState).status, "live");
  assert.equal(onError(initialLiveState).status, "reconnecting");
  assert.equal(onUnavailable(initialLiveState).status, "unavailable");

  const withPending = { ...initialLiveState, status: "live", pendingUpdates: 3 };
  // 断线不清空已累计的待更新。
  assert.equal(onError(withPending).pendingUpdates, 3);
  // 刷新后清零。
  assert.equal(onRefreshed(withPending).pendingUpdates, 0);
});

test("bannerCopy:有更新→提示刷新;重连/不可用→明确文案;空闲已连接→不打扰(null)", () => {
  assert.equal(bannerCopy({ ...initialLiveState, status: "live", pendingUpdates: 0 }), null);
  assert.equal(bannerCopy({ ...initialLiveState, status: "connecting", pendingUpdates: 0 }), null);

  const update = bannerCopy({ ...initialLiveState, status: "live", pendingUpdates: 2 });
  assert.equal(update.tone, "update");
  assert.match(update.text, /2 条新状态更新/);

  assert.equal(bannerCopy({ ...initialLiveState, status: "reconnecting" }).tone, "warn");
  assert.equal(bannerCopy({ ...initialLiveState, status: "unavailable" }).tone, "muted");
});
