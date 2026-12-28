# Kwils 直播中继(大疆链路③的 Kwils 版)

一次推流,三件事同时发生:

```
手机 App / 场馆机位 ──RTMP──▶ SRS(ECS:1935) ──forward──▶ 抖音 / B站 / 任意 RTMP
                                  │
                                  └──DVR 整场录制──▶ on_dvr ──▶ Kwils API
                                                               ├─ 移入用户云空间(计 2GB 配额)
                                                               └─ 供回放与 AI 高光分析
```

价值:推抖音的同时**自动留档 + 可跑 AI**;若用独立机位推流,手机完全解放(可开抖音看弹幕)。

## 接口(已实现并通过测试,tests/live.routes.test.ts)

| 接口 | 说明 |
| --- | --- |
| `GET /live/ingest`(登录) | 签发本人推流地址 `rtmp://<host>/live/<streamKey>`(幂等) |
| `PUT /live/restream`(登录) | 配置转推目标 `{platform,server,streamKey,enabled}`(如抖音推流码) |
| `GET /live/restream`(登录) | 查看已配置的转推目标 |
| `POST /live/hooks/on_publish` | SRS 开播鉴权:未知 streamKey 一律 403 拒推 |
| `POST /live/hooks/forward` | SRS 动态转推:返回该用户启用的平台完整地址列表 |
| `POST /live/hooks/on_dvr` | 录制完成:MP4 移入云空间(超 2GB 配额则保留在 DVR 目录不入库);防目录穿越 |

环境变量:`PUBLIC_RTMP_HOST`(默认 api.kwils.cn)。

## 上线步骤(SSH 恢复后,约 5 分钟)

```bash
# 1) 上传代码并部署 API(含新 live 路由与建表)
scp -r server/{src,schema.sql,deploy,docs,package.json,package-lock.json} root@47.114.125.179:/opt/kwils/server/
ssh root@47.114.125.179 'bash /opt/kwils/server/deploy/deploy.sh'

# 2) 安装 SRS 中继(Docker)
ssh root@47.114.125.179 'bash /opt/kwils/server/deploy/live/install-live.sh'

# 3) 阿里云控制台:安全组放行入方向 TCP 1935

# 4) 验证
curl -s https://api.kwils.cn/live/ingest            # 无 token → 401 即路由已上线
# App 登录后获取推流地址,用 App 内直推或 OBS 推一段,确认:
#   - 抖音侧收到画面(已配置转推时)
#   - 结束后录像出现在 App「云空间」
```

## 已知边界(如实)

- 抖音转推仍需用户提供**抖音推流码**(平台准入,见 App 内说明);B站实名即可拿码,适合先验真。
- 手机作为机位时仍需 App 保持前台(iOS 限制,大疆同款约束);"手机自由"需独立机位/边缘盒子直推中继(产品路线图)。
- `on_dvr` 对 SRS 永远回 `code:0`,任何入库异常只记日志、绝不打断推流;超配额录像保留在 `data/live-dvr/` 不丢失。
