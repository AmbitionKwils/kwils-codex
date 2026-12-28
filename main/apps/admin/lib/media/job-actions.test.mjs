import assert from "node:assert/strict";
import test from "node:test";

import {
  actionLabel,
  actionPendingLabel,
  actionSuccessMessage,
  cancelConfirmationCopy,
  isActionDisabled,
  userFacingError,
} from "./job-action-ux.mjs";

test("AI job retry/cancel actions expose operator-grade copy", () => {
  assert.equal(actionLabel("retry"), "重新排队");
  assert.equal(actionPendingLabel("retry"), "正在重试");
  assert.equal(actionSuccessMessage("retry"), "任务已重新排队");

  assert.equal(actionLabel("cancel"), "取消任务");
  assert.equal(actionPendingLabel("cancel"), "正在取消");
  assert.equal(actionSuccessMessage("cancel"), "任务已取消");
});

test("cancel action requires a clear confirmation copy", () => {
  assert.deepEqual(cancelConfirmationCopy("job-123"), {
    title: "确认取消 AI 任务",
    body: "取消后任务会进入 cancelled 状态，当前处理进度不会继续推进。此操作会写入审计日志。",
    confirmLabel: "确认取消",
    cancelLabel: "返回",
    target: "job-123",
  });
});

test("actions are disabled while any operation is pending", () => {
  assert.equal(isActionDisabled(null), false);
  assert.equal(isActionDisabled("retry"), true);
  assert.equal(isActionDisabled("cancel"), true);
});

test("server and network errors are converted into operator-facing copy", () => {
  assert.equal(userFacingError("JOB_ACTION_NOT_ALLOWED", 409), "当前任务状态不允许此操作");
  assert.equal(userFacingError(undefined, 503), "后台暂不可用，请确认实时数据连接后再试");
  assert.equal(userFacingError(undefined, 0), "网络错误，请重试");
});
