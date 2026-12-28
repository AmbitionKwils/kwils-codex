# Kwils Admin Online Deployment

目标域名: `admin.kwils.cn`

后台管理系统是 `apps/admin` 下的独立 Next.js 服务。推荐把它作为独立 Vercel 项目部署,不要和官网主站混在同一个项目里。

## 推荐架构

- 官网: `kwils.cn` / `www.kwils.cn`
- 后台: `admin.kwils.cn`
- API: `api.kwils.cn`
- AI/训练服务: `ai.kwils.cn` 或内网服务

这样官网、后台、API 和 AI 训练服务可以独立发布,后台更新不会影响主站。

## Vercel 项目配置

在 Vercel 新建项目时选择同一个代码仓库,然后设置:

| 配置项 | 值 |
| --- | --- |
| Framework Preset | Next.js |
| Root Directory | `apps/admin` |
| Install Command | `npm ci` |
| Build Command | `npm run build` |
| Output Directory | 留空,由 Next.js 自动处理 |
| Production Domain | `admin.kwils.cn` |

生产环境变量至少配置:

```bash
NEXT_PUBLIC_ADMIN_BASE_URL=https://admin.kwils.cn
ADMIN_JWT_SECRET=<long-random-secret>
ADMIN_LOGIN_EMAIL=<admin-email>
ADMIN_LOGIN_NAME=<admin-display-name>
ADMIN_LOGIN_PASSWORD_HASH=<scrypt-hash>
KWILS_API_BASE_URL=https://api.kwils.cn
KWILS_ADMIN_INTERNAL_TOKEN=<same-long-random-token-as-node-server>
```

`ADMIN_JWT_SECRET` 和 `KWILS_ADMIN_INTERNAL_TOKEN` 必须使用强随机值。不要把真实密钥写入仓库。

## DNS 设置

在 `kwils.cn` 的 DNS 服务商控制台添加:

| 类型 | 主机记录 | 记录值 | TTL |
| --- | --- | --- | --- |
| CNAME | `admin` | `cname.vercel-dns.com` | 600 |

添加后在 Vercel 项目 Domains 中绑定 `admin.kwils.cn`,等待 SSL 证书自动签发。

如果你使用 Cloudflare,建议先把 `admin` 记录设为 DNS only,等 Vercel 证书签发成功后再决定是否开启代理。

## 实时更新方式

推荐使用 GitHub + Vercel 自动部署:

1. 代码推送到 `main`。
2. GitHub Actions 执行 typecheck 和 build。
3. Vercel 自动发布到 `admin.kwils.cn`。

本仓库已预留 `.github/workflows/deploy-admin-vercel.yml`。需要在 GitHub Secrets 中配置:

```bash
VERCEL_TOKEN
VERCEL_ORG_ID
VERCEL_ADMIN_PROJECT_ID
```

也可以不用 GitHub Actions,直接使用 Vercel Git Integration。那样每次 push 到 `main` 也会自动部署,PR/分支会生成 Preview URL。

## 本地部署检查

```bash
cd apps/admin
npm ci
npm run typecheck
npm run build
```

如果本地检查通过,线上 Vercel 构建也应通过。

## 当前限制

- AI Provider 配置仍处于内存 mock 模式,生产需接数据库/KMS。
- Provider Key 的生产级加密还需要接 KMS 或数据库密钥管理。
- 生产登录使用服务端环境变量中的单管理员邮箱与 scrypt 密码哈希;多管理员、停用/审计和 MFA 仍需接数据库账户体系。
- AI 训练/文件上传/模型发布目前是 mock workflow,真实服务建议部署到独立 API/worker。
