# Kwils Admin Aliyun ECS Deployment

目标域名: `admin.kwils.cn`

既然 `kwils.cn` 已完成备案,后台推荐直接部署到阿里云 ECS,国内访问稳定性会明显优于 Vercel 直连。

## 推荐架构

- `kwils.cn`: 官网
- `admin.kwils.cn`: 管理后台,阿里云 ECS + Nginx + HTTPS
- `api.kwils.cn`: 后端 API
- `ai.kwils.cn`: AI Gateway / 训练服务,后续可独立部署

## DNS

在阿里云 DNS 添加:

| 类型 | 主机记录 | 记录值 |
| --- | --- | --- |
| A | `admin` | 你的 ECS 公网 IP |

同时确认 ECS 安全组已开放:

- TCP 80
- TCP 443
- TCP 22,建议只允许你的固定 IP

## 服务器初始化

以下以 Ubuntu 22.04 / 24.04 为例:

```bash
sudo apt update
sudo apt install -y git nginx curl ca-certificates
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt install -y nodejs
sudo npm i -g npm@latest
```

创建应用目录:

```bash
sudo mkdir -p /var/www/kwils
sudo chown -R $USER:$USER /var/www/kwils
git clone <your-git-repo-url> /var/www/kwils
```

## 环境变量

创建生产环境文件:

```bash
sudo mkdir -p /etc/kwils
sudo nano /etc/kwils/admin.env
```

至少填写:

```bash
NEXT_PUBLIC_ADMIN_BASE_URL=https://admin.kwils.cn
ADMIN_JWT_SECRET=<long-random-secret>
ADMIN_LOGIN_EMAIL=<admin-email>
ADMIN_LOGIN_NAME=<admin-display-name>
ADMIN_LOGIN_PASSWORD_HASH=<scrypt-hash>
KWILS_API_BASE_URL=https://api.kwils.cn
KWILS_ADMIN_INTERNAL_TOKEN=<same-long-random-token-as-node-server>
```

在本机安全输入生产密码并生成 scrypt 哈希:

```bash
cd apps/admin
read -s ADMIN_PASSWORD_INPUT
printf '%s' "$ADMIN_PASSWORD_INPUT" | npm run auth:hash-password
unset ADMIN_PASSWORD_INPUT
```

只把生成的哈希写入 `ADMIN_LOGIN_PASSWORD_HASH`,不要把明文密码写入仓库或命令历史。`ADMIN_JWT_SECRET` 和 `KWILS_ADMIN_INTERNAL_TOKEN` 必须使用强随机值,不要复用开发密钥。缺少生产认证三项时部署脚本会拒绝重启;缺少 `KWILS_ADMIN_INTERNAL_TOKEN` 时,媒体后台会回退演示数据且不能执行真实运维操作。

## 安装 systemd 服务

```bash
cd /var/www/kwils
sudo cp deploy/aliyun/kwils-admin.service /etc/systemd/system/kwils-admin.service
sudo systemctl daemon-reload
sudo systemctl enable kwils-admin
```

首次构建并启动:

```bash
cd /var/www/kwils/apps/admin
npm ci
npm run typecheck
npm run build
rm -rf .next/standalone/.next/static
cp -R .next/static .next/standalone/.next/static
sudo systemctl start kwils-admin
sudo systemctl status kwils-admin
```

## 配置 Nginx 和 HTTPS

先复制 Nginx 配置:

```bash
sudo cp /var/www/kwils/deploy/aliyun/kwils-admin.nginx.conf /etc/nginx/sites-available/kwils-admin.conf
sudo ln -sf /etc/nginx/sites-available/kwils-admin.conf /etc/nginx/sites-enabled/kwils-admin.conf
sudo nginx -t
```

申请 Let's Encrypt 证书:

```bash
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d admin.kwils.cn
sudo nginx -t
sudo systemctl reload nginx
```

也可以在阿里云购买/申请 SSL 证书,然后把证书路径替换到 `deploy/aliyun/kwils-admin.nginx.conf`。

## 手动更新

```bash
cd /var/www/kwils
bash deploy/aliyun/deploy-admin.sh
```

脚本会:

1. 拉取最新代码
2. 安装依赖
3. 执行 typecheck
4. 执行生产构建
5. 重启 `kwils-admin`

## 自动更新

已预留 GitHub Actions:

`.github/workflows/deploy-admin-aliyun.yml`

需要在 GitHub Secrets 配置:

```bash
ALIYUN_HOST=<ECS 公网 IP>
ALIYUN_USER=<SSH 用户>
ALIYUN_SSH_KEY=<SSH 私钥>
ALIYUN_PORT=22
ALIYUN_APP_DIR=/var/www/kwils
```

之后每次 push 到 `main`,且改动涉及 `apps/admin/**`、`packages/**` 或 `deploy/aliyun/**`,都会自动 SSH 到 ECS 构建并重启后台。

## 生产上线前必须处理

- 当前环境变量管理员仅适合作为单管理员过渡方案;多管理员上线前接数据库账号、加盐哈希、停用/审计和 MFA。
- 把 AI Provider Key 的 mock 加密替换成数据库 + KMS/密钥管理。
- 把 AI Provider 配置接数据库。
- 根据真实 API 地址配置 `KWILS_API_BASE_URL`。
- 若后台上传训练视频,确认 Nginx `client_max_body_size`、对象存储和后端上传链路都已配置。
