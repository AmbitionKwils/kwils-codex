# 部署 Kwils 后端到阿里云 ECS（让手机彻底独立）

目标：把后端跑在 `47.114.125.179`，用 `https://api.kwils.cn` 对外。完成后手机任意网络（含蜂窝）都能用，不再依赖你的 Mac。

> 假设系统是 **Ubuntu/Debian**（apt）。CentOS/Alibaba Cloud Linux 把 `apt-get` 换成 `dnf`/`yum`。
> 所有命令在 ECS 上以 **root** 执行，除非写明“在 Mac 上”。

---

## 0. 先决条件（控制台里点几下，我做不了）

1. **DNS**：在你的域名服务商（或阿里云云解析）给 `kwils.cn` 加一条记录：
   - 类型 `A`，主机记录 `api`，记录值 `47.114.125.179`。
   - 验证（在 Mac 上，关掉本机 VPN/代理后）：`dig +short api.kwils.cn` 应返回 `47.114.125.179`。
2. **安全组**：阿里云 ECS 安全组放行入方向端口 **80、443**（以及 SSH 的 22）。
   - 临时直连调试可顺带放行 8787，但正式只走 443 即可。

---

## 1. 在 Mac 上：把代码传到服务器

```bash
cd "/Users/kwils/Documents/New project"
rsync -avz --delete \
  --exclude node_modules --exclude dist --exclude data --exclude .env \
  server/ root@47.114.125.179:/opt/kwils/server/
```

## 2. 在 ECS 上：一次性环境安装

```bash
cd /opt/kwils/server
bash deploy/provision.sh        # 装 Node 22 + ffmpeg + nginx + certbot
```

## 3. 在 ECS 上：写生产环境变量

```bash
cp deploy/.env.production.example .env
# 至少要填 JWT_SECRET：
sed -i "s|^JWT_SECRET=.*|JWT_SECRET=$(openssl rand -hex 48)|" .env
nano .env    # 按需填 DEEPSEEK_*、SMTP_*、OSS_*（不填则：AI 用兜底文案、不发邮件、存本地磁盘）
```

> 安全：真实密钥只在服务器上填，别提交到 git。`.env` 已被忽略。

## 4. 在 ECS 上：构建并启动

```bash
bash deploy/deploy.sh           # npm ci + 构建 + 装 systemd 服务 + 启动
curl -s http://127.0.0.1:8787/health   # 应返回 {"success":true,...}
```

常用运维：
```bash
systemctl status kwils-api
journalctl -u kwils-api -n 80 --no-pager    # 看日志/排错
systemctl restart kwils-api
```

## 5. 在 ECS 上：nginx + HTTPS

```bash
cp deploy/nginx-api.kwils.cn.conf /etc/nginx/sites-available/api.kwils.cn
ln -sf /etc/nginx/sites-available/api.kwils.cn /etc/nginx/sites-enabled/api.kwils.cn
nginx -t && systemctl reload nginx

# 自动申请证书并改写成 HTTPS（需要第 0 步 DNS 已生效）
certbot --nginx -d api.kwils.cn --redirect -m 你的邮箱@example.com --agree-tos -n
```

验证（在 Mac 上，关代理）：
```bash
curl -s https://api.kwils.cn/health      # 应返回 {"success":true,...}
```

## 6. 之后更新代码（日常）

```bash
# Mac:
rsync -avz --delete --exclude node_modules --exclude dist --exclude data --exclude .env \
  server/ root@47.114.125.179:/opt/kwils/server/
# ECS:
bash /opt/kwils/server/deploy/deploy.sh
```

---

## 7. 让手机连公网（我来做）

第 5 步的 `https://api.kwils.cn/health` 一旦通了，告诉我，我就：
- iOS **Release** 版已配置连 `https://api.kwils.cn`，我直接给你真机装 Release 包；
- 之后手机用蜂窝/任意 Wi-Fi 都能登录、上传、跑 AI，**不再需要你的电脑**。

> 注意：Release 版只走 HTTPS（更安全），所以第 5 步证书必须先配好。
