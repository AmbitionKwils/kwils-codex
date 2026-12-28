# 推理服务

- 协议见 `../docs/INFERENCE_API.md`。
- 阶段1 mock:后端返回符合协议的模拟结构。
- 阶段2 端侧:CoreML(`ShuttleDetector.mlpackage` 等)在 App 内推理(见 ios `CaptureService` 插槽)。
- 阶段3 云端:`server/` 增 `/api/vision/*` 路由(见 `server/docs/CAPTURE_VISION_API.md`),GPU 推理。
