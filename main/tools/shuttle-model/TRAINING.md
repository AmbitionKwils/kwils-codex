# 训练羽球检测模型（Shuttle Detector）— 合规、可落地

目标：训练一个 Core ML 目标检测模型，输出 `shuttle`（羽球）框，命名为
`ShuttleDetector`，放进 App 即启用高精度球路识别。
（接入说明见 `ios/KwilsApp/ShuttleModel.md`。）

## 0. 授权前提（务必遵守）
- 只用**你自己拥有版权**的视频（自己拍的、或已确权的）。
- **不要**使用比赛转播 / 网上抓取的有版权视频来训练。

## 1. 采集
- 用手机横屏，固定机位（三脚架最好），拍清楚能看到羽球飞行的对打片段。
- 多场景：不同球馆、灯光、背景、远近，各拍几段，越多样模型越稳。
- 建议总时长 30 分钟以上，覆盖高远球 / 杀球 / 平抽 / 网前。

## 2. 抽帧（已自动完成一批）
已用 CC BY 3.0 的 Commons 比赛视频抽好帧：
- 全量：`dataset/china_open_2025/`（2529 帧）
- **待标注子集**：`dataset/to_label/`（422 帧，均匀抽样，先标这批）

想加自己的视频：
```bash
cd tools/shuttle-model
./extract_frames.sh ~/Movies/你的视频.mov ./dataset/clip1 5
```

## 3. 标注（最省力的免费流程）
Create ML 的目标检测**需要现成的 annotations.json**（它自己不画框），
所以用一个免费在线标注工具画框再导出即可：

1. 浏览器打开 **https://www.makesense.ai**（免费、无需注册、本地处理）。
2. Get Started ▸ Object Detection ▸ 拖入 `dataset/to_label/` 里的图片。
3. 新建一个标签：**`shuttle`**。
4. 逐张把**羽球**框出来；球被遮挡/出画的帧跳过即可。
5. Actions ▸ Export Annotations ▸ 选 **“Single file in VGG/COCO… → Create ML”** 格式，
   导出 `annotations.json`，和图片放进同一个文件夹（如 `dataset/labeled/`）。

> 想更快：先只标 100~150 张带球清楚的帧，也能训出第一个可用模型，之后再补。

## 4. 训练
- 打开 **Create ML**（Xcode ▸ Open Developer Tool ▸ Create ML）▸ New ▸ **Object Detection**。
- Training Data 选 `dataset/labeled/`（含图片 + annotations.json）。
- Train；完成后 **Output ▸ Get**，得到 `.mlpackage`。

## 5. 接入 App
1. 把导出的模型重命名为 **`ShuttleDetector.mlpackage`**。
2. 拖进 Xcode 工程，勾选 Target Membership = **Kwils**。
3. 重新构建。`CameraRecorder.usesShuttleModel` 变 true，自动走高精度路径。

## 备选：转换已有开源模型
若选用某个**许可证兼容（如 MIT/Apache，且训练数据来源合规）**的球类检测模型：
```bash
pip install coremltools
# 用 coremltools 把 PyTorch/ONNX 模型转成 Core ML，类别含 shuttle/ball
```
转换后同样命名 `ShuttleDetector` 接入。**接入前先核实该模型及其数据集的许可证。**

## 现状
- App 端插槽 + 逐帧推理 + 轨迹跟踪 + 击球计数：**已就绪**。
- 训练素材：**已自动备好**——CC BY 3.0 Commons 比赛视频（已下载）+ 抽帧 2529 张
  （子集 422 张待标注）。署名见 `CREDITS.txt`。
- 仅剩的人工步骤：**标注**（第 3 步，画羽球框）。标完我就能训练 + 导出 + 接入。
- 模型权重：**未打包**，等标注完成后训练产出再接入。
