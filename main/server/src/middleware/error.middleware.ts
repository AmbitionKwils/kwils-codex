import type { NextFunction, Request, Response } from "express";
import { AppError } from "../errors/app-error.js";
import { logger } from "../utils/logger.js";

export function errorMiddleware(
  error: unknown,
  _req: Request,
  res: Response,
  _next: NextFunction
): void {
  const requestId = res.locals.requestId as string | undefined;

  if (isPayloadTooLarge(error)) {
    res.status(413).json({
      success: false,
      error: {
        code: "VIDEO_TOO_LARGE",
        message: "视频文件过大，请缩短录像后重试。"
      },
      requestId
    });
    return;
  }

  if (error instanceof AppError) {
    logger.warn("request_failed", {
      requestId,
      code: error.code,
      statusCode: error.statusCode
    });
    res.status(error.statusCode).json({
      success: false,
      error: {
        code: error.code,
        message: error.message
      },
      requestId
    });
    return;
  }

  logger.error("request_failed", {
    requestId,
    code: "INTERNAL_ERROR"
  });
  res.status(500).json({
    success: false,
    error: {
      code: "INTERNAL_ERROR",
      message: "服务器暂时不可用，请稍后重试。"
    },
    requestId
  });
}

function isPayloadTooLarge(error: unknown): boolean {
  return typeof error === "object" && error !== null && "type" in error && error.type === "entity.too.large";
}
