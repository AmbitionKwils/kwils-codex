# 羽球检测模型插槽（Shuttle Detector slot）

App 已内置一个「羽球检测模型插槽」。放入一个授权 OK 的 Core ML 检测模型，
即可自动启用**高精度球路/击球识别**；没有模型时自动回退到 Apple Vision 的
几何轨迹检测（启发式，精度有限）。

代码位置：`Kwils/Features/CaptureService.swift`
- `loadShuttleModel()`：从 App bundle 查找模型并加载。
- `usesShuttleModel`：是否已启用高精度路径。
- `runCoreMLShuttle(_:_:)`：逐帧推理 + 飞行轨迹跟踪 + 击球计数。

## 如何接入模型

1. 准备一个 **Core ML 目标检测模型**（object detection），输出类别中包含
   羽球 / 球（shuttle / ball）。Vision 用 `VNCoreMLRequest` 包装，结果类型为
   `VNRecognizedObjectObservation`（带 boundingBox + confidence）。
2. 文件命名为 **`ShuttleDetector`**（`ShuttleDetector.mlpackage` 或编译后的
   `ShuttleDetector.mlmodelc`）。
3. 拖入 Xcode 工程，确认勾选 **Target Membership = Kwils**。
4. 重新构建。`usesShuttleModel` 变为 true，自动走高精度路径。

输入尺寸由 Vision 自动缩放（`imageCropAndScaleOption = .scaleFill`），无需手动改尺寸。

## ⚠️ 授权要求（接入前必须确认）

- **不得使用有版权的比赛转播视频**来训练或标注模型。
- 所用模型**及其训练数据**的许可证，必须允许本 App 的实际用途（如商用）。
- 研究界的羽球追踪模型（如 TrackNet 系列、ShuttleSet 数据集）多为研究/非商用
  授权——商用前需逐一核实许可，必要时取得授权或改用自采数据。

## 推荐的合规获取路径

- **A. 自采数据 + Create ML**：用自己拍摄/确权的羽球视频，抽帧标注羽球框，
  用 Xcode Create ML 训练 object detection 模型，直接导出 Core ML。数据完全自有，
  授权最干净。
- **B. 开源授权模型转换**：选一个许可证兼容（如 MIT/Apache）的球类检测模型，
  用 `coremltools` 转成 Core ML，按上面命名接入。需先核实其训练数据来源的授权。

> 注：当前仓库**未打包任何模型权重**，等候确认具体模型的许可证后再决定接入。
