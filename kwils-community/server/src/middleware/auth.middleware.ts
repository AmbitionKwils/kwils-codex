import type { NextFunction, Request, Response } from "express";
import type { AuthUser } from "../auth/auth.service.js";
import { AuthService } from "../auth/auth.service.js";
import { AppError } from "../errors/app-error.js";

export type AuthenticatedRequest = Request & {
  auth: AuthUser;
};

export function requireAuth(authService: AuthService) {
  return (req: Request, _res: Response, next: NextFunction): void => {
    const header = req.header("authorization");
    if (!header?.startsWith("Bearer ")) {
      next(new AppError(401, "UNAUTHORIZED", "请先登录后再继续。"));
      return;
    }
    try {
      (req as AuthenticatedRequest).auth = authService.verifyToken(header.slice(7));
      next();
    } catch (error) {
      next(error);
    }
  };
}
