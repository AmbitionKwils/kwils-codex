# 部署指南

## 导出
- ONNX:`scripts/export_onnx.py`;CoreML:`scripts/export_coreml.py`;TFLite:`scripts/export_tflite.py`。
- CoreML 命名 `ShuttleDetector.mlpackage` → 拖入 iOS 工程(见 `ios/KwilsApp/ShuttleModel.md`),`CameraRecorder` 自动启用。

## 推理三态(与 iOS VisionService.backend 对齐)
- `.mock`:无模型,前端假数据驱动 HUD。
- `.coreML`:端侧(球场/球员/姿态/v1 羽球)。
- `.cloud`:云端(羽球追踪/回合/高光/回放)→ `/api/vision/*`、`/api/replay/*`。

## 后端
- 现有 Node(server/):`vision.routes.ts` mock 已接;接 GPU 时换 `services/vision_service.py` 实现,协议不变。
- DB:`server/db/capture_schema.sql`(17 表)→ 迁移到 Postgres 上线。
