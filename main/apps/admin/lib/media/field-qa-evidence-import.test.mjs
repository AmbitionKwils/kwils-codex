import assert from "node:assert/strict";
import test from "node:test";

import { buildFieldQAArchivePayload, FIELD_QA_ENVIRONMENT } from "./field-qa-evidence-import.mjs";

test("空 SUMMARY.md 文本时拒绝归档,不假装成功", () => {
  const result = buildFieldQAArchivePayload({ operator: "QA", conclusion: "READY", summaryText: "   " });
  assert.equal(result.ok, false);
  assert.match(result.error, /粘贴/);
});

test("有效粘贴内容会固定 environment=device-field-qa", () => {
  const result = buildFieldQAArchivePayload({
    operator: "QA",
    conclusion: "BLOCKED",
    summaryText: "# Kwils 真机 Field QA 证据\n整体状态: BLOCKED",
  });
  assert.equal(result.ok, true);
  assert.equal(result.payload.environment, FIELD_QA_ENVIRONMENT);
  assert.equal(result.payload.conclusion, "BLOCKED");
  assert.equal(result.payload.ready, false);
  assert.ok(result.payload.evidenceText.includes("整体状态: BLOCKED"));
});

test("conclusion 为 READY 时 ready 为 true,其余非法值一律回退 BLOCKED", () => {
  const ready = buildFieldQAArchivePayload({ operator: "QA", conclusion: "READY", summaryText: "全部完成" });
  assert.equal(ready.payload.conclusion, "READY");
  assert.equal(ready.payload.ready, true);

  const bogus = buildFieldQAArchivePayload({ operator: "QA", conclusion: "SOMETHING_ELSE", summaryText: "文本" });
  assert.equal(bogus.payload.conclusion, "BLOCKED");
  assert.equal(bogus.payload.ready, false);
});

test("操作人留空时不阻塞归档,落一个明确占位而不是空字符串", () => {
  const result = buildFieldQAArchivePayload({ conclusion: "BLOCKED", summaryText: "文本" });
  assert.equal(result.payload.operator, "未填操作人");
});

test("粘贴内容里的 token 会被防御性脱敏", () => {
  const result = buildFieldQAArchivePayload({
    operator: "QA",
    conclusion: "BLOCKED",
    summaryText: "Authorization: Bearer abcdef1234567890abcd",
  });
  assert.equal(result.ok, true);
  assert.ok(!result.payload.evidenceText.includes("abcdef1234567890abcd"));
});
