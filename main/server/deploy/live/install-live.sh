#!/usr/bin/env bash
# 安装/更新 Kwils 直播中继(SRS)。在 ECS 上以 root 运行,前置:
#   1. 代码已在 /opt/kwils/server 且 kwils-api 已部署(bash deploy/deploy.sh)
#   2. Docker 已安装(provision 阶段缺的话:curl -fsSL https://get.docker.com | bash)
#   3. 阿里云安全组放行入方向 TCP 1935(RTMP)
set -euo pipefail

cd /opt/kwils/server

command -v docker >/dev/null || { echo "ERROR: docker 未安装"; exit 1; }

mkdir -p data/live-dvr
# Docker Hub 在国内 ECS 常超时:优先 SRS 官方阿里云镜像,tag 回 ossrs/srs:5 供 systemd 单元使用
docker pull ossrs/srs:5 || {
  echo "Docker Hub 超时,改用阿里云镜像源…"
  docker pull registry.cn-hangzhou.aliyuncs.com/ossrs/srs:5
  docker tag registry.cn-hangzhou.aliyuncs.com/ossrs/srs:5 ossrs/srs:5
}

install -m 644 deploy/live/kwils-srs.service /etc/systemd/system/kwils-srs.service
systemctl daemon-reload
systemctl enable kwils-srs
systemctl restart kwils-srs

sleep 2
echo "---- SRS 状态 ----"
systemctl --no-pager -l status kwils-srs | head -8
echo "---- RTMP 端口 ----"
ss -lnt | grep 1935 || echo "(1935 未监听,查看: journalctl -u kwils-srs -n 50)"
echo
echo "完成。用户推流地址形如: rtmp://api.kwils.cn/live/<streamKey>"
echo "streamKey 由 App 内「Kwils 云中继」获取(GET /live/ingest)。"
