import { rateLimit } from "express-rate-limit";
import { env } from "../config/env.js";

export function createAIRateLimiter(
  windowMs = env.aiRateLimitWindowMs,
  limit = env.aiRateLimitMax
) {
  return rateLimit({
    windowMs,
    limit,
    standardHeaders: "draft-7",
    legacyHeaders: false,
    handler: (_req, res) => {
      res.status(429).json({
        success: false,
        error: {
          code: "RATE_LIMITED",
          message: "请求过于频繁，请稍后再试。"
        },
        requestId: res.locals.requestId
      });
    }
  });
}

export function createAuthRateLimiter(windowMs = 10 * 60_000, limit = 20) {
  return rateLimit({
    windowMs,
    limit,
    standardHeaders: "draft-7",
    legacyHeaders: false,
    skipSuccessfulRequests: true,
    handler: (_req, res) => {
      res.status(429).json({
        success: false,
        error: {
          code: "AUTH_RATE_LIMITED",
          message: "登录或注册尝试过于频繁，请稍后再试。"
        },
        requestId: res.locals.requestId
      });
    }
  });
}
