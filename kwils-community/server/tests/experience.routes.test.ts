import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { describe, it } from "node:test";
import request from "supertest";
import { createApp } from "../src/app.js";
import { KwilsDatabase } from "../src/db/database.js";

describe("experience routes", () => {
  it("returns the public five-surface bootstrap contract", async () => {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "kwils-experience-test-"));
    try {
      const response = await request(createApp({
        database: new KwilsDatabase(path.join(directory, "kwils.sqlite"))
      }))
        .get("/experience/bootstrap")
        .expect(200);

      assert.equal(response.body.success, true);
      assert.equal(response.body.data.source, "server-fixture");
      assert.equal(response.body.data.home.connectedDeviceCount, 2);
      assert.equal(response.body.data.arena.availableVenueCount, 3);
      assert.equal(response.body.data.capture.frameRate, 60);
      assert.equal(response.body.data.profile.cloudQuotaGB, 200);
      assert.deepEqual(response.body.data.community.topics, [
        "#反手挑球技巧",
        "#后场进攻训练",
        "#双打跑位配合"
      ]);
    } finally {
      fs.rmSync(directory, { recursive: true, force: true });
    }
  });
});
