import { createHash } from "node:crypto";
import { env } from "../config/env.js";
import { KwilsDatabase } from "../db/database.js";
import { parseJSONObject, type JSONCompletionRequest } from "./deepseek.provider.js";

export interface CloudCoachProvider {
  generateJSON(request: JSONCompletionRequest): Promise<unknown>;
}

type CoachInput = { text: string };
type CoachOutput = { content: string; source: "gemini" | "template" | "cache" };

export class GeminiProvider implements CloudCoachProvider {
  constructor(
    private readonly apiKey = env.geminiApiKey,
    private readonly model = env.geminiModel,
    private readonly timeoutMs = env.geminiTimeoutMs
  ) {}

  async generateJSON(request: JSONCompletionRequest): Promise<unknown> {
    if (!this.apiKey) throw new Error("Gemini is not configured");
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.timeoutMs);
    try {
      const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(this.model)}:generateContent`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-goog-api-key": this.apiKey },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: request.systemPrompt }] },
          contents: [{ role: "user", parts: [{ text: request.userPrompt }] }],
          generationConfig: { responseMimeType: "application/json", maxOutputTokens: request.maxTokens ?? 500 }
        }),
        signal: controller.signal
      });
      if (!response.ok) throw new Error(`Gemini status ${response.status}`);
      const payload = await response.json() as { candidates?: Array<{ content?: { parts?: Array<{ text?: string }> } }> };
      const text = payload.candidates?.[0]?.content?.parts?.map((part) => part.text ?? "").join("");
      if (!text?.trim()) throw new Error("Gemini empty response");
      return parseJSONObject(text);
    } finally {
      clearTimeout(timeout);
    }
  }
}

export class CloudCoachService {
  constructor(
    private readonly database: KwilsDatabase,
    private readonly provider: CloudCoachProvider = new GeminiProvider(),
    private readonly apiKeyAvailable = Boolean(env.geminiApiKey),
    private readonly capCents = env.cloudCoachMonthlyCapCents,
    private readonly maxCallCostCents = env.cloudCoachMaxCallCostCents,
    private readonly now: () => Date = () => new Date()
  ) {}

  async postMatchReport(input: CoachInput): Promise<CoachOutput> {
    const fallback = `赛后复盘：${input.text.slice(0, 180)}。建议回看关键分的发接发选择，并选一个最需要改进的环节进行针对训练。`;
    return this.generate("post_match_report", input, fallback,
      "根据球员提供的比赛描述写一段克制、可执行的赛后复盘，不虚构比分、技术动作或视频识别结果。");
  }

  async highlightCaption(input: CoachInput): Promise<CoachOutput> {
    const fallback = `比赛高光：${input.text.slice(0, 180)}。#羽毛球 #比赛记录`;
    return this.generate("highlight_caption", input, fallback,
      "根据球员提供的高光描述写一条简洁自然的中文发布文案，不虚构比分、地点或人物。");
  }

  private async generate(kind: string, input: CoachInput, fallback: string, instruction: string): Promise<CoachOutput> {
    const key = createHash("sha256").update(`${kind}\n${input.text}`).digest("hex");
    const cached = this.database.cloudCoachCachedResult(key) as CoachOutput | undefined;
    if (cached && typeof cached.content === "string") return { ...cached, source: "cache" };
    const month = this.now().toISOString().slice(0, 7);
    if (!this.apiKeyAvailable || !this.database.consumeCloudCoachBudget(month, this.maxCallCostCents, this.capCents)) {
      return { content: fallback, source: "template" };
    }
    try {
      const response = await this.provider.generateJSON({
        systemPrompt: `${instruction}\n只输出 JSON：{"content":"..."}`,
        userPrompt: input.text,
        maxTokens: 320
      }) as { content?: unknown };
      if (typeof response?.content !== "string" || !response.content.trim()) return { content: fallback, source: "template" };
      const result: CoachOutput = { content: response.content.trim(), source: "gemini" };
      this.database.cacheCloudCoachResult(key, result, new Date(this.now().getTime() + 24 * 60 * 60_000).toISOString());
      return result;
    } catch {
      // The pre-call worst-case reservation is retained, so concurrent calls cannot exceed the cap.
      return { content: fallback, source: "template" };
    }
  }
}
