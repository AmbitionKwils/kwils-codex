import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const here = path.dirname(fileURLToPath(import.meta.url));
const adminRoot = path.resolve(here, "..", "..");

function read(relativePath) {
  return fs.readFileSync(path.join(adminRoot, relativePath), "utf8");
}

test("production login does not expose or accept development account fixtures", () => {
  const form = read("app/admin/login/LoginForm.tsx");
  const page = read("app/admin/login/page.tsx");
  const route = read("app/api/admin/auth/login/route.ts");
  const accounts = read("lib/admin/accounts.ts");

  assert.ok(accounts.includes('import "server-only"'), "开发账号夹具必须限制在服务端");
  assert.ok(!form.includes("DEV_ACCOUNTS"), "客户端登录表单不得打包开发账号夹具");
  assert.ok(!form.includes("setPassword(a.password)"), "客户端不得自动填充夹具密码");
  assert.ok(page.includes('process.env.NODE_ENV === "production"'), "生产登录页必须隐藏开发账号");
  assert.ok(route.includes("ADMIN_LOGIN_PASSWORD_HASH"), "生产登录必须使用非明文密码哈希");
  assert.ok(route.includes("verifyScryptPassword"), "生产登录必须验证 scrypt 哈希");
  assert.ok(route.includes('status: 503'), "生产认证未配置时必须 fail closed");
});

test("production sessions do not fall back to the public development JWT secret", () => {
  for (const relativePath of ["lib/admin/session.ts", "proxy.ts"]) {
    const source = read(relativePath);
    assert.ok(source.includes('isProduction ? ""'), `${relativePath} 生产环境缺密钥时必须保持空值`);
    assert.ok(!source.includes('process.env.ADMIN_JWT_SECRET || "kwils-dev'), `${relativePath} 不得在生产直接回退公开开发密钥`);
  }
});
