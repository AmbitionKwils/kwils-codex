import assert from "node:assert/strict";
import test from "node:test";

import { buildReleaseCheckSummary } from "./release-check-summary.mjs";
import { releaseEvidenceGateItem } from "../media/media-preflight.mjs";

const allPassRows = [
  { id: "rc1", status: "通过" },
  { id: "rc2", status: "通过" },
  { id: "rc3", status: "范围排除" },
];

test("门禁 missing(后端未配置)→ 整页 blocked,即使所有 RC 行通过,且摘要含发布证据未 accepted", () => {
  const gate = releaseEvidenceGateItem({ live: false });
  const summary = buildReleaseCheckSummary({ gate, rows: allPassRows });
  assert.equal(summary.overall, "blocked");
  assert.equal(summary.canRelease, false);
  assert.equal(summary.gateBlocked, true);
  assert.ok(summary.blockers.some((b) => b.includes("发布证据未被 accepted")));
  assert.notEqual(summary.label, "RC 通过 · 可进入下一步");
});

test("门禁 missing(已连后端但无 accepted)→ 整页 blocked", () => {
  const gate = releaseEvidenceGateItem({ live: true, hasAccepted: false, acceptedCount: 0 });
  const summary = buildReleaseCheckSummary({ gate, rows: allPassRows });
  assert.equal(summary.overall, "blocked");
  assert.ok(summary.blockers.some((b) => b.includes("发布证据未被 accepted")));
});

test("门禁 found + 所有 RC 行通过 → 整页 ready,不额外加发布证据 blocker,展示 acceptedCount", () => {
  const gate = releaseEvidenceGateItem({ live: true, hasAccepted: true, acceptedCount: 3 });
  const summary = buildReleaseCheckSummary({ gate, rows: allPassRows });
  assert.equal(summary.overall, "ready");
  assert.equal(summary.canRelease, true);
  assert.equal(summary.gateBlocked, false);
  assert.equal(summary.blockers.length, 0);
  assert.equal(summary.acceptedCount, 3);
});

test("门禁 found 但存在 P0 阻塞行 → 整页 blocked(由行驱动,非发布证据门禁)", () => {
  const gate = releaseEvidenceGateItem({ live: true, hasAccepted: true, acceptedCount: 1 });
  const rows = [{ id: "a", status: "通过" }, { id: "b", status: "P0 阻塞" }];
  const summary = buildReleaseCheckSummary({ gate, rows });
  assert.equal(summary.overall, "blocked");
  assert.equal(summary.gateBlocked, false);
  assert.ok(summary.blockers.some((b) => b.includes("P0 阻塞")));
  assert.ok(!summary.blockers.some((b) => b.includes("发布证据未被 accepted")));
});

test("门禁 found + 仅 P1 跟进 → 整页 warn(暂不发布)", () => {
  const gate = releaseEvidenceGateItem({ live: true, hasAccepted: true, acceptedCount: 1 });
  const rows = [{ id: "a", status: "通过" }, { id: "b", status: "P1 跟进" }];
  const summary = buildReleaseCheckSummary({ gate, rows });
  assert.equal(summary.overall, "warn");
  assert.equal(summary.canRelease, false);
});
