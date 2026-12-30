import { createHash } from "node:crypto";
import { env } from "../config/env.js";
import { KwilsDatabase } from "../db/database.js";
import { parseJSONObject, type JSONCompletionRequest } from "./deepseek.provider.js";

export interface CloudCoachProvider {
  generateJSON(request: JSONCompletionRequest): Promise<unknown>;
}

type CoachInput = { text: string };
type CoachOutput = { content: string; source: "amd" | "adaption" | "gemini" | "template" | "cache" };
type CloudCoachOptions = {
  amdProvider?: CloudCoachProvider;
  adaptionProvider?: CloudCoachProvider;
  geminiProvider?: CloudCoachProvider;
  amdApiKeyAvailable?: boolean;
  adaptionApiKeyAvailable?: boolean;
  geminiApiKeyAvailable?: boolean;
  amdDailyBudgetPts?: number;
  amdMaxCallCostPts?: number;
  adaptionCreditsCap?: number;
  adaptionMaxCallCostCredits?: number;
  geminiMonthlyCapCents?: number;
  geminiMaxCallCostCents?: number;
  now?: () => Date;
};

export class AMDProvider implements CloudCoachProvider {
  constructor(
    private readonly apiKey = env.amdApiKey,
    private readonly baseURL = env.amdBaseURL,
    private readonly model = env.amdModel,
    private readonly timeoutMs = env.amdTimeoutMs
  ) {}

  async generateJSON(request: JSONCompletionRequest): Promise<unknown> {
    if (!this.apiKey) throw new Error("AMD is not configured");
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.timeoutMs);
    try {
      const response = await fetch(`${this.baseURL.replace(/\/$/, "")}/chat/completions`, {
        method: "POST",
        headers: { Authorization: `Bearer ${this.apiKey}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          model: this.model,
          messages: [
            { role: "system", content: request.systemPrompt },
            { role: "user", content: request.userPrompt }
          ],
          response_format: { type: "json_object" },
          max_tokens: request.maxTokens ?? 320,
          stream: false
        }),
        signal: controller.signal
      });
      if (!response.ok) throw new Error(`AMD status ${response.status}`);
      const payload = await response.json() as { choices?: Array<{ message?: { content?: string | null } }> };
      const content = payload.choices?.[0]?.message?.content;
      if (!content?.trim()) throw new Error("AMD empty response");
      return parseJSONObject(content);
    } finally {
      clearTimeout(timeout);
    }
  }
}

export class AdaptionProvider implements CloudCoachProvider {
  constructor(
    private readonly apiKey = env.adaptionApiKey,
    private readonly baseURL = env.adaptionBaseURL,
    private readonly model = env.adaptionModel,
    private readonly timeoutMs = env.adaptionTimeoutMs
  ) {}

  async generateJSON(request: JSONCompletionRequest): Promise<unknown> {
    if (!this.apiKey) throw new Error("Adaption is not configured");
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.timeoutMs);
    try {
      const response = await fetch(`${this.baseURL.replace(/\/$/, "")}/chat/completions`, {
        method: "POST",
        headers: { Authorization: `Bearer ${this.apiKey}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          model: this.model,
          messages: [
            { role: "system", content: request.systemPrompt },
            { role: "user", content: request.userPrompt }
          ],
          response_format: { type: "json_object" },
          max_tokens: request.maxTokens ?? 320,
          stream: false
        }),
        signal: controller.signal
      });
      if (!response.ok) throw new Error(`Adaption status ${response.status}`);
      const payload = await response.json() as { choices?: Array<{ message?: { content?: string | null } }> };
      const content = payload.choices?.[0]?.message?.content;
      if (!content?.trim()) throw new Error("Adaption empty response");
      return parseJSONObject(content);
    } finally {
      clearTimeout(timeout);
    }
  }
}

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

function beijingDay(date: Date): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Shanghai", year: "numeric", month: "2-digit", day: "2-digit"
  }).formatToParts(date);
  const part = (type: Intl.DateTimeFormatPartTypes) => parts.find((item) => item.type === type)?.value ?? "";
  return `${part("year")}-${part("month")}-${part("day")}`;
}

function matchDataPrompt(text: string): string {
  return text
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[已省略个人信息]")
    .replace(/(?:\+?\d[\d .()-]{7,}\d)/g, "[已省略个人信息]")
    .replace(/https?:\/\/\S+/gi, "[已省略个人信息]")
    .replace(/(?:姓名|昵称|账号|手机号|电话|微信|邮箱)\s*[:：]?\s*[^，。；;\n]{1,40}/gi, "[已省略个人信息]")
    .replace(/(?:地址|地点|城市|场馆|球馆)\s*[:：]?\s*[^，。；;\n]{1,40}/gi, "[已省略个人信息]")
    .slice(0, 2_000);
}

export class CloudCoachService {
  private readonly amdProvider: CloudCoachProvider;
  private readonly adaptionProvider: CloudCoachProvider;
  private readonly geminiProvider: CloudCoachProvider;
  private readonly amdApiKeyAvailable: boolean;
  private readonly adaptionApiKeyAvailable: boolean;
  private readonly geminiApiKeyAvailable: boolean;
  private readonly amdDailyBudgetPts: number;
  private readonly amdMaxCallCostPts: number;
  private readonly adaptionCreditsCap: number;
  private readonly adaptionMaxCallCostCredits: number;
  private readonly geminiMonthlyCapCents: number;
  private readonly geminiMaxCallCostCents: number;
  private readonly now: () => Date;

  constructor(private readonly database: KwilsDatabase, options: CloudCoachOptions = {}) {
    this.amdProvider = options.amdProvider ?? new AMDProvider();
    this.adaptionProvider = options.adaptionProvider ?? new AdaptionProvider();
    this.geminiProvider = options.geminiProvider ?? new GeminiProvider();
    this.amdApiKeyAvailable = options.amdApiKeyAvailable ?? Boolean(env.amdApiKey);
    this.adaptionApiKeyAvailable = options.adaptionApiKeyAvailable ?? Boolean(env.adaptionApiKey);
    this.geminiApiKeyAvailable = options.geminiApiKeyAvailable ?? Boolean(env.geminiApiKey);
    this.amdDailyBudgetPts = options.amdDailyBudgetPts ?? env.amdDailyBudgetPts;
    this.amdMaxCallCostPts = options.amdMaxCallCostPts ?? env.amdMaxCallCostPts;
    this.adaptionCreditsCap = options.adaptionCreditsCap ?? env.adaptionCreditsCap;
    this.adaptionMaxCallCostCredits = options.adaptionMaxCallCostCredits ?? env.adaptionMaxCallCostCredits;
    this.geminiMonthlyCapCents = options.geminiMonthlyCapCents ?? env.cloudCoachMonthlyCapCents;
    this.geminiMaxCallCostCents = options.geminiMaxCallCostCents ?? env.cloudCoachMaxCallCostCents;
    this.now = options.now ?? (() => new Date());
  }

  async postMatchReport(input: CoachInput): Promise<CoachOutput> {
    const fallback = `赛后复盘：${input.text.slice(0, 180)}。建议回看关键分的发接发选择，并选一个最需要改进的环节进行针对训练。`;
    return this.generate("post_match_report", input, fallback,
      "根据比赛数据写一段克制、可执行的赛后复盘，不虚构比分、技术动作或视频识别结果。只使用比分、回合、技术表现等比赛信息；忽略并勿复述姓名、联系方式、账号、地点和其他个人信息。输出简体中文。JSON 格式：{\"content\":\"...\"}");
  }

  async highlightCaption(input: CoachInput): Promise<CoachOutput> {
    const fallback = `比赛高光：${input.text.slice(0, 180)}。#羽毛球 #比赛记录`;
    return this.generate("highlight_caption", input, fallback,
      "根据比赛数据写一条简洁自然的中文高光文案，不虚构比分、地点或人物。只使用比分、回合、技术表现等比赛信息；忽略并勿复述姓名、联系方式、账号、地点和其他个人信息。JSON 格式：{\"content\":\"...\"}");
  }

  private async generate(kind: string, input: CoachInput, fallback: string, instruction: string): Promise<CoachOutput> {
    const key = createHash("sha256").update(`${kind}\n${input.text}`).digest("hex");
    const cached = this.database.cloudCoachCachedResult(key) as CoachOutput | undefined;
    if (cached && typeof cached.content === "string") return { ...cached, source: "cache" };
    const request: JSONCompletionRequest = {
      systemPrompt: `${instruction}\n只输出 JSON：{\"content\":\"...\"}`,
      userPrompt: matchDataPrompt(input.text),
      maxTokens: 320
    };
    const now = this.now();
    const day = beijingDay(now);
    if (this.amdApiKeyAvailable && this.database.consumeCloudCoachAmdBudget(day, this.amdMaxCallCostPts, this.amdDailyBudgetPts)) {
      const result = await this.tryProvider(this.amdProvider, request, "amd");
      if (result) return this.cache(key, result);
    }
    if (this.adaptionApiKeyAvailable && this.database.consumeCloudCoachAdaptionBudget(this.adaptionMaxCallCostCredits, this.adaptionCreditsCap)) {
      const result = await this.tryProvider(this.adaptionProvider, request, "adaption");
      if (result) return this.cache(key, result);
    }
    const month = now.toISOString().slice(0, 7);
    if (this.geminiApiKeyAvailable && this.database.consumeCloudCoachBudget(month, this.geminiMaxCallCostCents, this.geminiMonthlyCapCents)) {
      const result = await this.tryProvider(this.geminiProvider, request, "gemini");
      if (result) return this.cache(key, result);
    }
    return { content: fallback, source: "template" };
  }

  private async tryProvider(provider: CloudCoachProvider, request: JSONCompletionRequest, source: "amd" | "adaption" | "gemini"): Promise<CoachOutput | undefined> {
    try {
      const response = await provider.generateJSON(request) as { content?: unknown };
      if (typeof response?.content !== "string" || !response.content.trim()) return undefined;
      return { content: response.content.trim(), source };
    } catch {
      // Keep the pre-call reservation so concurrent calls cannot exceed either provider budget.
      return undefined;
    }
  }

  private cache(key: string, result: CoachOutput): CoachOutput {
    this.database.cacheCloudCoachResult(key, result, new Date(this.now().getTime() + 24 * 60 * 60_000).toISOString());
    return result;
  }
}
