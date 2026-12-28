# Kwils 管理后台(apps/admin)

Kwils 的运营管理后台,与营销站(根目录 Next.js 静态导出站)**前后台分离**:
营销站为静态导出(`output: export`),无法承载需要服务端的后台;因此后台是
一个**独立的、带服务端的 Next.js 应用**(支持中间件 / API 路由 / 服务端会话)。

## 启动

```bash
cd apps/admin
npm install      # 首次
npm run dev      # 开发,监听 3001
```

- 后台访问地址:**http://localhost:3001/admin**
- 登录页:**http://localhost:3001/admin/login**
- 登录后进入:**http://localhost:3001/admin/dashboard**

> 营销站仍在 3000(`npm run dev` 于仓库根目录),互不影响。

## 进入与鉴权

- 未登录访问任意 `/admin/*` → 自动 307 跳转 `/admin/login?next=...`(`proxy.ts`)。
- 登录成功 → 进入 `/admin/dashboard`。
- 普通用户看不到后台入口:营销站不含任何后台链接,只有下列角色账号能登录。
- 双重防护:Edge 中间件 + 每个后台页面服务端 `requireSession()/requireRoles()`。

## 测试账号(仅开发,见 `lib/admin/accounts.ts`)

| 角色 | 邮箱 | 密码 |
| --- | --- | --- |
| 超级管理员 super_admin | admin@kwils.com | KwilsAdmin123 |
| 运营 operator | operator@kwils.com | KwilsOperator123 |
| AI 管理员 ai_admin | ai@kwils.com | KwilsAI123 |
| 场馆管理员 venue_admin | venue@kwils.com | KwilsVenue123 |
| 内容审核员 reviewer | reviewer@kwils.com | KwilsReviewer123 |

> `lib/admin/accounts.ts` 仅在开发环境生效,不会进入生产登录页。生产环境必须设置
> `ADMIN_LOGIN_EMAIL`、`ADMIN_LOGIN_PASSWORD_HASH` 和强随机 `ADMIN_JWT_SECRET`;
> 多管理员正式上线前仍需接数据库账户、停用/审计与 MFA。

## 角色 → 可访问页面(唯一事实来源:`lib/admin/nav.ts`)

`super_admin` 可访问全部。其余角色:

| 角色 | 可访问页面(路由) |
| --- | --- |
| operator | 用户 `/admin/users`、内容 `/admin/content`、举报 `/admin/reports`、约球 `/admin/matches` |
| ai_admin | 数据集 `/admin/datasets`、标注 `/admin/annotation`、训练 `/admin/training`、模型 `/admin/models`、AI 任务 `/admin/ai-tasks` |
| venue_admin | 场馆 `/admin/venues`、设备 `/admin/devices`、球场 `/admin/courts` |
| reviewer | 内容审核 `/admin/content-review`、举报处理 `/admin/report-handling` |

所有角色都可访问 `/admin/dashboard`。越权访问(如 operator 打开 `/admin/datasets`)
会被服务端 `requireRoles()` 自动跳回 `/admin/dashboard`。

## 目录

```
apps/admin/
├─ proxy.ts                      # /admin/* 登录守卫(未登录跳登录页)
├─ lib/admin/
│  ├─ nav.ts                     # 角色 + 导航 + 权限矩阵(单一事实来源)
│  ├─ accounts.ts                # 开发测试账号(生产删除)
│  ├─ jwt.ts                     # HS256 JWT(Web Crypto)
│  └─ session.ts                 # 服务端会话:getSession/requireSession/requireRoles
└─ app/
   ├─ api/admin/auth/{login,logout,me}/route.ts
   └─ admin/
      ├─ login/                  # 独立登录页
      └─ (panel)/               # 登录后布局(侧边栏按角色过滤)
         ├─ dashboard/
         └─ [section]/           # users / datasets / venues … 统一动态页 + 角色守卫
```

业务页当前为开发阶段占位骨架,后续对接 `server/`(Express)的数据接口。

## 后台重点:媒体运营(Media Operations)

旧的智能助手壳与 3D 指挥中心已**整体移除**(旧助手路由、API、配置页、首页 3D 舞台、助手库与相关导航入口)。当前后台聚焦真实可用的媒体运营闭环:

- `/admin/media/dashboard` 总览、`/recordings` 录像、`/assets` 媒体资产、`/ai-jobs` AI 任务(可重试/取消)、`/failed-jobs` 失败任务、`/exports` 导出、`/audit` 审计 —— 配置 `KWILS_API_BASE_URL` + `KWILS_ADMIN_INTERNAL_TOKEN` 后读 Node 后端真实数据,否则回退演示数据。
- `/admin/settings/ai-providers` 保留为**中性的 AI Operations Provider 配置**(独立 `lib/ai-providers`,纯内存、无 fs;不再依赖旧助手库)。API Key 仅显示前后 4 位。
