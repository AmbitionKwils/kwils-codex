import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { CloudCoachService, type CloudCoachProvider } from "../src/ai/cloud-coach.service.js";
import { KwilsDatabase } from "../src/db/database.js";

class CoachProvider implements CloudCoachProvider {
  calls = 0;
  async generateJSON() {
    this.calls += 1;
    return { content: "云端生成的复盘建议。" };
  }
}

describe("CloudCoachService", () => {
  it("stops Gemini at the monthly $9 ceiling and returns a local template", async () => {
    const database = new KwilsDatabase(":memory:");
    const provider = new CoachProvider();
    const service = new CloudCoachService(database, provider, true, 900, 9, () => new Date("2026-12-30T00:00:00Z"));

    for (let index = 0; index < 100; index += 1) {
      const result = await service.postMatchReport({ text: `比赛复盘 ${index}` });
      assert.equal(result.source, "gemini");
    }
    const capped = await service.postMatchReport({ text: "第 101 次不同请求" });
    assert.equal(capped.source, "template");
    assert.match(capped.content, /赛后复盘/);
    assert.equal(provider.calls, 100);
    assert.deepEqual(database.cloudCoachBudget("2026-12"), { usedCents: 900, capCents: 900 });
  });

  it("works without a Gemini key and caches successful results", async () => {
    const database = new KwilsDatabase(":memory:");
    const provider = new CoachProvider();
    const noKey = new CloudCoachService(database, provider, false, 900, 9, () => new Date("2026-12-30T00:00:00Z"));
    assert.equal((await noKey.highlightCaption({ text: "后场连续防守后反击" })).source, "template");
    assert.equal(provider.calls, 0);

    const service = new CloudCoachService(database, provider, true, 900, 9, () => new Date("2026-12-30T00:00:00Z"));
    assert.equal((await service.highlightCaption({ text: "网前扑杀得分" })).source, "gemini");
    const cached = await service.highlightCaption({ text: "网前扑杀得分" });
    assert.equal(cached.source, "cache");
    assert.equal(provider.calls, 1);
    assert.equal(database.cloudCoachBudget("2026-12").usedCents, 9);
  });
});
