import "server-only";
import type { Role } from "./nav";

// ⚠️ 开发阶段测试账号 —— 仅用于本地/开发环境登录后台。
// 生产环境必须:① 删除本文件并接入真实管理员账户体系(数据库 + 加盐哈希);
//              ② 设置环境变量 ADMIN_JWT_SECRET。
// 这些不是 .env 里的敏感密钥,而是产品需求里指定的测试夹具,可公开记录。

export interface DevAccount {
  email: string;
  password: string;
  name: string;
  role: Role;
}

export const DEV_ACCOUNTS: DevAccount[] = [
  { email: "admin@kwils.com", password: "KwilsAdmin123", name: "超级管理员", role: "super_admin" },
  { email: "operator@kwils.com", password: "KwilsOperator123", name: "运营人员", role: "operator" },
  { email: "ai@kwils.com", password: "KwilsAI123", name: "AI 管理员", role: "ai_admin" },
  { email: "venue@kwils.com", password: "KwilsVenue123", name: "场馆管理员", role: "venue_admin" },
  // 需求里 reviewer 为角色但未给账号,这里补一个测试账号方便验证审核后台。
  { email: "reviewer@kwils.com", password: "KwilsReviewer123", name: "内容审核员", role: "reviewer" },
];

export function findAccount(email: string): DevAccount | undefined {
  const e = email.trim().toLowerCase();
  return DEV_ACCOUNTS.find((a) => a.email.toLowerCase() === e);
}
