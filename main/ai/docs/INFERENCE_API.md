# 推理服务 API 协议(前端 visionService ↔ 后端)

所有接口 JSON;鉴权沿用现有 JWT(Authorization: Bearer)。

## POST /api/vision/court-detect
in: `{ "frameBase64": "...", "cameraId": "cam01" }` 或 `{ "videoId": "uuid" }`
out: `{ "corners": [[x,y]x4], "lines": [...], "confidence": 0.96, "status": "success|failed|low_light" }`

## POST /api/vision/player-detect
in: `{ "frameBase64": "..." }`
out: `{ "players": [{ "id":"A1","bbox":[x,y,w,h],"side":"near" }], "mode": "singles|doubles" }`

## POST /api/vision/shuttlecock-detect
in: `{ "frames": ["b64", "b64", "b64"] }` (连续帧)
out: `{ "points": [{ "t":0,"x":.5,"y":.3,"visible":true }], "speedIndex": 0 }`

## POST /api/vision/highlight-detect
in: `{ "videoId": "uuid" }`  → 202 + jobId
out(job): `{ "highlights": [{ "start":..,"end":..,"type":..,"confidence":.. }] }`

## POST /api/vision/rally-segment
in: `{ "videoId": "uuid" }` → jobId
out(job): `{ "rallies": [{ "id":1,"start":..,"end":..,"strokes":.. }] }`

## POST /api/replay/generate
in: `{ "videoId": "uuid", "style": "match|training|social|slowmo", "highlightJobs": [...] }`
out: `{ "jobId": "uuid" }`

## GET /api/replay/status/:jobId
out: `{ "step": "sync|rally|highlight|timeline|cover|clip", "progress": 0..1, "etaSeconds": 0, "status": "running|done|failed", "result": {...} }`

> 阶段:Mock(前端假数据)→ 本地 CoreML(端侧)→ 云端(本协议)。后端可先返回 mock 结构,前端不改即可切真。
