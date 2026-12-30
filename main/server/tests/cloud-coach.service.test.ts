import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { CloudCoachService, type CloudCoachProvider } from "../src/ai/cloud-coach.service.js";
import { KwilsDatabase } from "../src/db/database.js";

class CoachProvider implements CloudCoachProvider {
  calls = 0;
  constructor(private readonly result: unknown = { content: "云端生成的复盘建议。" }, private readonly error?: Error) {}
  async generateJSON() {
    this.calls += 1;
    if (this.error) throw this.error;
    return this.result;
  }
}

const fixedNow = () => new Date("2026-12-30T15:59:59Z");

describe("CloudCoachService provider chain", () => {
  it("uses AMD first and does not call Gemini after AMD succeeds", async () => {
    const database = new KwilsDatabase(":memory:");
    const amd = new CoachProvider({ content: "AMD 复盘" });
    const gemini = new CoachProvider();
    const service = new CloudCoachService(database, {
      amdProvider: amd, geminiProvider: gemini, amdApiKeyAvailable: true, geminiApiKeyAvailable: true, now: fixedNow
    });
    const result = await service.postMatchReport({ text: "21:18，第三局关键回合" });
    assert.equal(result.source, "amd");
    assert.equal(amd.calls, 1);
    assert.equal(gemini.calls, 0);
    assert.deepEqual(database.cloudCoachAmdBudget("2026-12-30"), { usedPts: 1, capPts: 4 });
  });

  it("falls through to Gemini after AMD returns 429", async () => {
    const database = new KwilsDatabase(":memory:");
    const amd = new CoachProvider(undefined, new Error("AMD status 429"));
    const gemini = new CoachProvider({ content: "Gemini 复盘" });
    const service = new CloudCoachService(database, {
      amdProvider: amd, geminiProvider: gemini, amdApiKeyAvailable: true, geminiApiKeyAvailable: true, now: fixedNow
    });
    const result = await service.postMatchReport({ text: "第二局 18:21" });
    assert.equal(result.source, "gemini");
    assert.equal(amd.calls, 1);
    assert.equal(gemini.calls, 1);
  });

  it("uses Adaption second and falls through to Gemini only after Adaption fails", async () => {
    const database = new KwilsDatabase(":memory:");
    const amd = new CoachProvider(undefined, new Error("AMD status 403"));
    const adaption = new CoachProvider({ content: "Adaption 复盘" });
    const gemini = new CoachProvider();
    const service = new CloudCoachService(database, {
      amdProvider: amd, adaptionProvider: adaption, geminiProvider: gemini,
      amdApiKeyAvailable: true, adaptionApiKeyAvailable: true, geminiApiKeyAvailable: true, now: fixedNow
    });
    const result = await service.postMatchReport({ text: "21:18，第三局关键回合" });
    assert.equal(result.source, "adaption");
    assert.equal(amd.calls, 1);
    assert.equal(adaption.calls, 1);
    assert.equal(gemini.calls, 0);
    assert.deepEqual(database.cloudCoachAdaptionBudget(), { usedCredits: 1, capCredits: 900 });
  });

  it("falls through from Adaption to Gemini and sends only match data", async () => {
    const database = new KwilsDatabase(":memory:");
    const requests: Array<{ systemPrompt: string; userPrompt: string }> = [];
    const adaption: CloudCoachProvider = {
      async generateJSON(request) {
        requests.push(request);
        throw new Error("Adaption timeout");
      }
    };
    const gemini = new CoachProvider({ content: "Gemini 复盘" });
    const service = new CloudCoachService(database, {
      adaptionProvider: adaption, geminiProvider: gemini,
      amdApiKeyAvailable: false, adaptionApiKeyAvailable: true, geminiApiKeyAvailable: true, now: fixedNow
    });
    const result = await service.postMatchReport({ text: "比分 21:18，姓名：林某，地址：上海，邮箱 a@example.com，网前回合" });
    assert.equal(result.source, "gemini");
    assert.equal(requests.length, 1);
    assert.match(requests[0].userPrompt, /21:18/);
    assert.match(requests[0].userPrompt, /网前回合/);
    assert.doesNotMatch(requests[0].userPrompt, /林某|上海|a@example.com/);
    assert.deepEqual(database.cloudCoachAdaptionBudget(), { usedCredits: 1, capCredits: 900 });
  });

  it("does not reserve Adaption Credits when its key is missing", async () => {
    const database = new KwilsDatabase(":memory:");
    const adaption = new CoachProvider();
    const gemini = new CoachProvider({ content: "Gemini 复盘" });
    const service = new CloudCoachService(database, {
      adaptionProvider: adaption, geminiProvider: gemini,
      amdApiKeyAvailable: false, adaptionApiKeyAvailable: false, geminiApiKeyAvailable: true, now: fixedNow
    });
    assert.equal((await service.postMatchReport({ text: "21:18" })).source, "gemini");
    assert.equal(adaption.calls, 0);
    assert.deepEqual(database.cloudCoachAdaptionBudget(), { usedCredits: 0, capCredits: 900 });
  });

  it("falls through to Gemini when AMD daily budget is exhausted", async () => {
    const database = new KwilsDatabase(":memory:");
    assert.equal(database.consumeCloudCoachAmdBudget("2026-12-30", 4, 4), true);
    const amd = new CoachProvider();
    const gemini = new CoachProvider({ content: "Gemini 复盘" });
    const service = new CloudCoachService(database, {
      amdProvider: amd, geminiProvider: gemini, amdApiKeyAvailable: true, geminiApiKeyAvailable: true,
      amdDailyBudgetPts: 4, now: fixedNow
    });
    const result = await service.postMatchReport({ text: "第一局 21:19" });
    assert.equal(result.source, "gemini");
    assert.equal(amd.calls, 0);
    assert.equal(gemini.calls, 1);
    assert.deepEqual(database.cloudCoachAmdBudget("2026-12-30"), { usedPts: 4, capPts: 4 });
  });

  it("falls through to Gemini when AMD key is missing", async () => {
    const database = new KwilsDatabase(":memory:");
    const amd = new CoachProvider();
    const gemini = new CoachProvider({ content: "Gemini 复盘" });
    const service = new CloudCoachService(database, {
      amdProvider: amd, geminiProvider: gemini, amdApiKeyAvailable: false, geminiApiKeyAvailable: true, now: fixedNow
    });
    const result = await service.highlightCaption({ text: "第三局 21:17，连续防守" });
    assert.equal(result.source, "gemini");
    assert.equal(amd.calls, 0);
    assert.equal(gemini.calls, 1);
  });

  it("returns a local template when all providers are unavailable and preserves the $9 Gemini cap", async () => {
    const database = new KwilsDatabase(":memory:");
    const amd = new CoachProvider();
    const gemini = new CoachProvider();
    const noKeys = new CloudCoachService(database, {
      amdProvider: amd, geminiProvider: gemini, amdApiKeyAvailable: false, geminiApiKeyAvailable: false, now: fixedNow
    });
    assert.equal((await noKeys.highlightCaption({ text: "后场连续防守后反击" })).source, "template");
    assert.equal(amd.calls + gemini.calls, 0);

    const budgeted = new CloudCoachService(database, {
      amdProvider: amd, geminiProvider: gemini, amdApiKeyAvailable: false, geminiApiKeyAvailable: true,
      geminiMonthlyCapCents: 9, geminiMaxCallCostCents: 9, now: fixedNow
    });
    assert.equal((await budgeted.postMatchReport({ text: "limit request" })).source, "gemini");
    assert.equal((await budgeted.postMatchReport({ text: "past cap request" })).source, "template");
    assert.equal(database.cloudCoachBudget("2026-12").usedCents, 9);
  });
});
