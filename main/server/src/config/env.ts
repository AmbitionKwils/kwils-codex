import "dotenv/config";
import path from "node:path";

const supportedModels = new Set(["deepseek-chat", "deepseek-reasoner"]);

function readPositiveInteger(name: string, fallback: number): number {
  const value = Number.parseInt(process.env[name] ?? "", 10);
  return Number.isFinite(value) && value > 0 ? value : fallback;
}

function readBoolean(name: string, fallback: boolean): boolean {
  const value = process.env[name]?.trim().toLowerCase();
  if (!value) return fallback;
  return ["1", "true", "yes", "on"].includes(value);
}

function readModel(): string {
  // Default to a real DeepSeek model; allow any explicitly-set model (custom proxies),
  // falling back to a known-good one only when the value is empty.
  const model = process.env.DEEPSEEK_MODEL?.trim();
  if (model && model.length > 0) {
    return model;
  }
  return supportedModels.has("deepseek-chat") ? "deepseek-chat" : "deepseek-reasoner";
}

function readBaseURL(): string {
  const value = process.env.DEEPSEEK_BASE_URL?.trim() || "https://api.deepseek.com";
  try {
    const url = new URL(value);
    if (url.protocol !== "https:") {
      return "https://api.deepseek.com";
    }
    return url.toString().replace(/\/$/, "");
  } catch {
    return "https://api.deepseek.com";
  }
}

function readHTTPSURL(name: string, fallback: string): string {
  const value = process.env[name]?.trim() || fallback;
  try {
    const url = new URL(value);
    return url.protocol === "https:" ? url.toString() : fallback;
  } catch {
    return fallback;
  }
}

export const env = {
  nodeEnv: process.env.NODE_ENV?.trim() || "development",
  runtimeEnvironment: process.env.KWILS_ENVIRONMENT?.trim() || "development",
  featureFlagNamespace: process.env.KWILS_FEATURE_FLAG_NAMESPACE?.trim() || "development.ios",
  host: process.env.KWILS_BIND_HOST?.trim() || "0.0.0.0",
  port: readPositiveInteger("PORT", 8787),
  dataDir: path.resolve(process.env.KWILS_DATA_DIR?.trim() || "data"),
  jwtSecret: process.env.JWT_SECRET?.trim() || "kwils-local-development-secret-change-me",
  jwtExpiresInSeconds: readPositiveInteger("JWT_EXPIRES_IN_SECONDS", 60 * 60 * 24 * 30),
  uploadMaxBytes: readPositiveInteger("UPLOAD_MAX_BYTES", 512 * 1024 * 1024),
  mediaWorkerEnabled: readBoolean("MEDIA_WORKER_ENABLED", (process.env.NODE_ENV?.trim() || "development") !== "production"),
  mediaWorkerPollMs: readPositiveInteger("MEDIA_WORKER_POLL_MS", 2_000),
  ffmpegPath: process.env.FFMPEG_PATH?.trim() || "ffmpeg",
  ffprobePath: process.env.FFPROBE_PATH?.trim() || "ffprobe",
  // 每用户免费云空间配额(默认 2GB)。视频与图片共同计入。
  storageQuotaBytes: readPositiveInteger("STORAGE_QUOTA_BYTES", 2 * 1024 * 1024 * 1024),
  // 直播中继:对外公布的 RTMP 主机(SRS 所在域名/IP,端口 1935)。
  publicRtmpHost: process.env.PUBLIC_RTMP_HOST?.trim() || "api.kwils.cn",
  // 对外公网基址:把境外资讯封面图改写成 api.kwils.cn 代理 URL,绕过国内对 i0.wp.com 等的封锁。
  publicBaseUrl: process.env.PUBLIC_BASE_URL?.trim() || "https://api.kwils.cn",
  deepseekApiKey: process.env.DEEPSEEK_API_KEY?.trim() || "",
  deepseekBaseURL: readBaseURL(),
  deepseekModel: readModel(),
  deepseekTimeoutMs: readPositiveInteger("DEEPSEEK_TIMEOUT_MS", 15_000),
  geminiApiKey: process.env.GEMINI_API_KEY?.trim() || "",
  geminiModel: process.env.GEMINI_MODEL?.trim() || "gemini-2.0-flash",
  geminiTimeoutMs: readPositiveInteger("GEMINI_TIMEOUT_MS", 12_000),
  amdApiKey: process.env.AMD_API_KEY?.trim() || "",
  amdBaseURL: readHTTPSURL("AMD_BASE_URL", "https://developer.amd.com.cn/radeon/api/v1"),
  amdModel: process.env.AMD_MODEL?.trim() || "DeepSeek-V4-Flash",
  amdTimeoutMs: readPositiveInteger("AMD_TIMEOUT_MS", 12_000),
  adaptionApiKey: process.env.ADAPTION_API_KEY?.trim() || "",
  adaptionBaseURL: readHTTPSURL("ADAPTION_BASE_URL", "https://api.prod.adaptionlabs.ai/api/v1"),
  adaptionModel: process.env.ADAPTION_MODEL?.trim() || "deepseek-v4.1-flash-1017",
  adaptionTimeoutMs: readPositiveInteger("ADAPTION_TIMEOUT_MS", 12_000),
  adaptionCreditsCap: readPositiveInteger("ADAPTION_CREDITS_CAP", 900),
  adaptionMaxCallCostCredits: readPositiveInteger("ADAPTION_MAX_CALL_COST_CREDITS", 1),
  amdDailyBudgetPts: readPositiveInteger("AMD_DAILY_BUDGET_PTS", 4),
  amdMaxCallCostPts: readPositiveInteger("AMD_MAX_CALL_COST_PTS", 1),
  cloudCoachMonthlyCapCents: Math.min(900, readPositiveInteger("CLOUD_COACH_MONTHLY_CAP_CENTS", 900)),
  cloudCoachMaxCallCostCents: readPositiveInteger("CLOUD_COACH_MAX_CALL_COST_CENTS", 9),
  aiRateLimitWindowMs: readPositiveInteger("AI_RATE_LIMIT_WINDOW_MS", 60_000),
  aiRateLimitMax: readPositiveInteger("AI_RATE_LIMIT_MAX", 20),
  badmintonNewsFeedURL: readHTTPSURL("BADMINTON_NEWS_FEED_URL", "https://badmintonasia.org/feed/"),
  badmintonNewsTimeoutMs: readPositiveInteger("BADMINTON_NEWS_TIMEOUT_MS", 8_000),
  badmintonNewsCacheTtlMs: readPositiveInteger("BADMINTON_NEWS_CACHE_TTL_MS", 5 * 60_000),
  // 资讯中文化在后台预热时进行,可放宽超时(不阻塞用户),提升整段翻译成功率。
  badmintonNewsLocalizeTimeoutMs: readPositiveInteger("BADMINTON_NEWS_LOCALIZE_TIMEOUT_MS", 30_000),
  // Aliyun OSS object storage. When all required values are present, uploaded videos,
  // covers and AI highlight exports are mirrored to OSS and served from there.
  ossRegion: process.env.OSS_REGION?.trim() || "",
  ossAccessKeyId: process.env.OSS_ACCESS_KEY_ID?.trim() || "",
  ossAccessKeySecret: process.env.OSS_ACCESS_KEY_SECRET?.trim() || "",
  ossBucket: process.env.OSS_BUCKET?.trim() || "",
  ossEndpoint: process.env.OSS_ENDPOINT?.trim() || "",
  ossPublicBaseURL: process.env.OSS_PUBLIC_BASE_URL?.trim() || ""
};
