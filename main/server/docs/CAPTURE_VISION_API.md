# Capture / Vision / Replay 后端 API 协议

鉴权:沿用现有 JWT(`Authorization: Bearer <token>`)。错误返回 `{ "error": { "code", "message" } }`。

## 录像
- `POST /api/recordings` 创建录像记录(metadata)
- `GET  /api/recordings` 列表(支持 ?status=&mode=&storage=)
- `GET  /api/recordings/:id` 详情
- `DELETE /api/recordings/:id` 删除
- `POST /api/recordings/:id/files` 上传分片/封面(multipart)

## 视觉(详见 ai/docs/INFERENCE_API.md)
- `POST /api/vision/court-detect`
- `POST /api/vision/player-detect`
- `POST /api/vision/shuttlecock-detect`
- `POST /api/vision/highlight-detect` → jobId
- `POST /api/vision/rally-segment` → jobId

## 回放
- `POST /api/replay/generate` → jobId
- `GET  /api/replay/status/:jobId`

## 机位 / 球场
- `GET/POST/PATCH/DELETE /api/cameras`
- `GET/POST /api/court-templates`

## 落地状态
现有后端已具备:auth、videos 上传/取/删、AI 文本(DeepSeek)、本地 ffmpeg/sharp 高光。
**待新增**:vision/* 推理路由(先返回 mock,接 GPU 后切真)、cameras、court-templates、matches、training、replay_jobs。schema 见 `db/capture_schema.sql`。
