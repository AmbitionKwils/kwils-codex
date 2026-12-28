import { env } from "../config/env.js";
import { AppError } from "../errors/app-error.js";
import { logger } from "../utils/logger.js";

export interface JSONCompletionRequest {
  systemPrompt: string;
  userPrompt: string;
  maxTokens?: number;
}

export interface AIProvider {
  generateJSON(request: JSONCompletionRequest): Promise<unknown>;
}

interface DeepSeekResponse {
  choices?: Array<{
    message?: {
      content?: string | null;
    };
  }>;
}

export class DeepSeekProvider implements AIProvider {
  constructor(
    private readonly apiKey = env.deepseekApiKey,
    private readonly baseURL = env.deepseekBaseURL,
    private readonly model = env.deepseekModel,
    private readonly timeoutMs = env.deepseekTimeoutMs
  ) {}

  async generateJSON(request: JSONCompletionRequest): Promise<unknown> {
    if (!this.apiKey) {
      throw new AppError(
        503,
        "AI_NOT_CONFIGURED",
        "AI 服务尚未配置，请联系管理员。"
      );
    }

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), this.timeoutMs);

    try {
      const response = await fetch(`${this.baseURL}/chat/completions`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${this.apiKey}`,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          model: this.model,
          messages: [
            { role: "system", content: request.systemPrompt },
            { role: "user", content: request.userPrompt }
          ],
          response_format: { type: "json_object" },
          thinking: { type: "disabled" },
          max_tokens: request.maxTokens ?? 700,
          stream: false
        }),
        signal: controller.signal
      });

      if (!response.ok) {
        logger.warn("deepseek_request_failed", {
          statusCode: response.status,
          model: this.model
        });
        throw mapProviderStatus(response.status);
      }

      const payload = (await response.json()) as DeepSeekResponse;
      const content = payload.choices?.[0]?.message?.content;
      if (!content?.trim()) {
        throw new AppError(
          502,
          "AI_EMPTY_RESPONSE",
          "AI 服务没有返回可用内容，请重新生成。"
        );
      }

      return parseJSONObject(content);
    } catch (error) {
      if (error instanceof AppError) {
        throw error;
      }
      if (error instanceof Error && error.name === "AbortError") {
        throw new AppError(504, "AI_TIMEOUT", "AI 生成超时，请稍后重试。");
      }
      throw new AppError(
        502,
        "AI_PROVIDER_UNAVAILABLE",
        "AI 服务暂时不可用，请稍后重试。"
      );
    } finally {
      clearTimeout(timeout);
    }
  }
}

export function parseJSONObject(content: string): unknown {
  const unfenced = content
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/, "")
    .trim();

  try {
    return JSON.parse(unfenced);
  } catch {
    const firstBrace = unfenced.indexOf("{");
    const lastBrace = unfenced.lastIndexOf("}");
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      try {
        return JSON.parse(unfenced.slice(firstBrace, lastBrace + 1));
      } catch {
        // Fall through to the stable client-facing error.
      }
    }
    throw new AppError(
      502,
      "AI_INVALID_JSON",
      "AI 服务返回格式异常，请重新生成。"
    );
  }
}

function mapProviderStatus(statusCode: number): AppError {
  if (statusCode === 401 || statusCode === 403) {
    return new AppError(503, "AI_AUTH_FAILED", "AI 服务配置异常，请联系管理员。");
  }
  if (statusCode === 429) {
    return new AppError(503, "AI_BUSY", "AI 服务当前繁忙，请稍后重试。");
  }
  return new AppError(502, "AI_PROVIDER_ERROR", "AI 服务暂时不可用，请稍后重试。");
}
