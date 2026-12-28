# Kwils 羽毛球 AI — AGPL 合规审计报告（M3 第一批）

> 审计范围：`main/ai/`、`main/tools/shuttle-model/`，以及 `main/ios/KwilsApp/Kwils/Core/AI/`（只读核对）。
> 审计依据：`KWILS_MASTER_DIRECTIVE.md` 第 3.3 节 / 第 8 节 / 第 9 节、`main/ai/docs/GITHUB_EVALUATION.md`、`main/ai/docs/DATASET_PLAN.md`。
> 商用合规路线：**Apple Vision / Create ML + TrackNet（MIT 架构，自采数据自训）+ MMPose/RTMDet（Apache-2.0）**；**商用禁用 AGPL-3.0（YOLOv8 / Ultralytics）**。
> 本次 PR 策略：**只审计、定级并给出替换路径，不大规模删除现有模型脚本/参考目录**。

---

## 1. 审计总览结论

1. **当前代码运行时依赖（Python / Swift）无实际 AGPL `import` 或权重打包**：
   - `main/ai/training/*.py`、`main/ai/inference/*.py`、`main/ai/scripts/*.py`、`main/ai/eval/*.py` 均未 `import ultralytics`，仓库内未提交任何 `*.pt` / `*.mlpackage` 权重文件（已在 `.gitignore` 拦截）。
   - `main/tools/shuttle-model/` **无 AGPL 依赖**：`autolabel.py` 仅依赖 `numpy`（BSD-3）、`Pillow`（HPND）、`scipy`（BSD-3），输出 Create ML 格式；`extract_frames.sh` 仅离线调用本机 `ffmpeg` 命令行抽帧（不链接入 iOS App 或后端二进制）。
   - `main/ios/KwilsApp/Kwils/Core/AI/`（只读核对 7 个 Swift 文件）仅导入 Apple 系统框架（`AVFoundation`、`Combine`、`CoreImage`、`CoreML`、`CoreMedia`、`CoreVideo`、`Foundation`、`ImageIO`、`OSLog`、`UIKit`、`Vision`），未引入任何第三方或 AGPL 代码/权重；且 `CoreMLShuttleDetectionProvider` 已内置 `ShuttleDetector.validation.json` 验收门禁（要求 `validationStatus == "approved"`）。
2. **存在 1 项 P0 上架阻断级 AGPL 产物/训练路径风险、4 项 P1 脚本/配置漂移风险、2 项 P2 文档/格式命名清理项**，以及 `tools/shuttle-model/` 的 **1 项训练素材版权隔离提醒**（非 AGPL，但涉及赛事画面商用边界）。
3. **跨模块只读发现（本 PR 不改动）**：`main/server/src/db/database.ts`（L3667–L3668）与 `main/apps/admin/lib/admin/data/resources.ts`（L240–L241）的管理后台演示种子数据仍展示 `base: "YOLOv8n"`，需在后续后端/Admin PR 中替换为合规模型名称。

---

## 2. AGPL 与合规风险位置清单

| 风险等级 | 文件路径与行号 | 实际使用 / 引用内容 | 许可证与合规问题 | 替换路径与落地动作 |
| --- | --- | --- | --- | --- |
| **P0（高 / 商用阻断）** | `main/ai/docs/BASELINE_TRAINING_RESULTS.md`（L13, L22, L24, L44–L47, L60–L71） | 记录的 `player_detection_baseline` 使用 `Ultralytics 8.4.63` + `YOLOv8n`（`yolo detect train ... model=yolov8n.pt`）产出 `best.pt`。虽然 `.pt` 未入库，但该文档作为当前唯一“跑通基线”被引用。 | **AGPL-3.0**（Ultralytics）。未经商业授权不得用于闭源商用 App 或云端推理服务；且仅 151/27 帧公开数据，不代表真实球场性能。 | 1. 明确冻结该基线为**仅限历史管线验证记录，严禁打包上架或部署云端**。<br>2. 端侧球员检测改用 **Apple Vision（人体检测/姿态）** 或 **Create ML Object Detection**；若需跨平台/云端检测，改用 **MMDetection / RTMDet（Apache-2.0）** + ONNX → Core ML（`coremltools`，BSD-3-Clause）。<br>3. 使用自采 ≥20 场球场数据重训后更新基线报告。 |
| **P1（中 / 传染与误用风险）** | `main/ai/reference/ultralytics/NOTE.md`（L1–L7） | 指导开发者手动 `git clone https://github.com/ultralytics/ultralytics ai/reference/ultralytics/repo`。 | 若开发者在本地克隆并直接导入或复制代码进入训练/导出脚本，会触发 **AGPL-3.0 传染风险**。 | 本 PR 保留不删；下一批 M3 治理 PR 中移除该参考引导或在 CI/pre-commit 加入禁用检查（禁止 `import ultralytics` 与依赖清单出现 `ultralytics`）。 |
| **P1（中 / 配置漂移）** | `main/ai/configs/shuttlecock.yaml`（L3） | `arch: tracknet           # tracknet \| yolo` | 配置文件注释仍将 `yolo` 列为备选架构。 | 锁定商用路线为 `tracknet`（MIT 架构，自采自训）或端侧 `createml` / 云端 `rtmdet`（Apache-2.0）；后续在配置加载层校验并拒绝 `yolo`/`ultralytics` 选项。 |
| **P1（中 / 脚手架漂移）** | `main/ai/training/train_player_detector.py`（L2, L6） | 脚手架注释与 CLI 描述：`球员检测 (YOLO/RTMDet, Apache 优先)`。 | 尚未 `import ultralytics`，但脚手架文案允许回退到 YOLO。 | 后续实现训练脚本时移除 YOLO 分支，仅实现 **RTMDet（Apache-2.0）** 或 **Create ML** 导出流程。 |
| **P1（中 / 脚手架漂移）** | `main/ai/training/train_shuttlecock_detector.py`（L2, L13） | L2 提及 `TrackNet-style heatmap or YOLO small-object`；L13 已有告警注释禁止商用 Ultralytics YOLO。 | 无实际 AGPL 导入，但 docstring 仍保留 YOLO 字样。 | 后续实现时按 **TrackNetV3（MIT 架构）** 自训或 **Create ML** 端侧检测落地，并同步清理 docstring。 |
| **P2（低 / 格式命名易混淆）** | `main/ai/scripts/convert_to_yolo.py`（L1–L7）、`main/ai/docs/ANNOTATION_GUIDE.md`（L15）、`main/ai/docs/DATASET_SPEC.md`（L19） | `convert_to_yolo.py` 目前为空模板（无 `ultralytics` 依赖）；文档提及 `YOLO txt` 归一化框文本格式。 | 纯文本标注坐标格式（`class cx cy w h`）本身**不受 AGPL 约束**，但命名为 `yolo` 易误导后续接入 Ultralytics 工具链。 | 统一优先采用 **COCO JSON（`convert_to_coco.py`，适配 MMDet/RTMDet/MMPose）**、**Create ML `annotations.json`** 与 **TrackNet CSV**；保留文本格式转换脚本时在文件头明确标注“仅纯文本格式转换，禁止导入 ultralytics”。 |
| **P2（低 / 文档路线不一致）** | `main/ai/README.md`（L23, L25） | 模型清单表仍将 `YOLO 小目标`、`YOLO-pose / RTMDet` 列为“首选方案”。（注：`GITHUB_EVALUATION.md` L10/L13 与 `DATA_SOURCE_REPORT.md` L16/L28 已正确标注 AGPL-3.0 禁止商用。） | 与 `KWILS_MASTER_DIRECTIVE.md` §3.3 / §9 路线冲突。 | 后续文档同步 PR 中将 `main/ai/README.md` 首选方案更新为 `TrackNet (MIT) / Create ML` 与 `Apple Vision / RTMDet + RTMPose (Apache-2.0)`。 |

---

## 3. `main/tools/shuttle-model/` 专项审计

| 检查对象 | AGPL 依赖 | 实际依赖与工具链 | 风险等级 | 合规结论与建议 |
| --- | --- | --- | --- | --- |
| `main/tools/shuttle-model/autolabel.py`（L1–L191） | **无** | Python 标准库 + `numpy`（BSD-3）+ `Pillow`（HPND）+ `scipy`（BSD-3），纯三帧差分 + 轨迹连接，输出 Create ML `annotations.json`。 | **低（代码合规）** | 可直接保留作为自采视频半自动羽球预标注工具。 |
| `main/tools/shuttle-model/extract_frames.sh`（L1–L36） | **无** | 本地命令行 `ffmpeg` 离线抽帧（LGPL/GPL 视本机编译选项而定，非 AGPL），不链接、不打包进 App 或后端服务。 | **低（工具合规）** | 仅用于开发者本机离线抽帧，不触发 App 闭源传染；注意输入视频必须权属清晰。 |
| `main/tools/shuttle-model/TRAINING.md`（L17–L19, L30, L59–L61）与 `CREDITS.txt`（L1–L7） | **无 AGPL** | 引用 Wikimedia Commons 的 `China Open 2025` 视频（`CC BY 3.0`，署名 `Badminton Sphere`）作为待标注抽帧素材（视频/帧本身已被 `.gitignore` 排除，未入库）；L30 提及开源浏览器标注工具 `makesense.ai`（离线出框 JSON，不产生代码传染）。 | **P1（非 AGPL，数据版权风险）** | 虽然许可标注为 CC BY 3.0，但属于赛事现场/转播画面，与 `DATASET_PLAN.md`（“商用只用自采+用户授权，绕开转播”）和 `ShuttleModel.md` 存在潜在第三方转播权/肖像权风险。**结论**：该批素材仅限研发管线验证，正式商用 `ShuttleDetector.mlpackage` 必须使用用户自采 20 场球馆录像重新标注与训练，并附 `LICENSE_SOURCE.md`。 |

---

## 4. 已有正向合规护栏与跨模块只读记录

- **已有正向护栏**：
  - `main/ai/scripts/download_public_datasets.py`（L5–L14）已对 `shuttleset22`（源自 BWF 转播视频）设置 `commercial_ok = False`，默认拒绝下载，必须显式传 `--research`。
  - `main/.gitignore` 与根目录 `.gitignore` 已忽略 `*.pt`、`main/ai/datasets/`、`main/tools/shuttle-model/videos/`、`main/tools/shuttle-model/dataset/`，防止未确权数据或 AGPL 权重意外入库。
- **跨模块只读发现（超出本 PR 修改边界，仅记录不改动）**：
  - `main/server/src/db/database.ts`（L3667–L3668）：后端管理台种子数据写有 `base: "YOLOv8n"`（`player_detection_baseline` 与 `court_detector_v0`）。
  - `main/apps/admin/lib/admin/data/resources.ts`（L240–L241）：Admin 前端演示数据同样写有 `base: "YOLOv8n"`（`t7001` 与 `t7002`）。
  - `main/docs/KWILS_SOURCE_CONTROL_BASELINE.md`（L118）：历史基线文档记录了 `ai/yolov8n.pt` 已被 `.gitignore` 排除。
  - 以上两处后端/Admin 演示种子数据建议由对应模块责任人在后续 PR 中更新为真实合规基线模型名，避免对外展示误导。

---

## 5. 推荐替换路线与后续批次计划

| 模块 | 原风险方案 | 商用合规替换路线 | 许可 |
| --- | --- | --- | --- |
| 球场标定 | 占位 / 演示中提及 YOLOv8n | Apple Vision 矩形/线段辅助 + 手动 4 点标定；v1 分割/角点自训（PyTorch BSD + 自采数据） | Apple SDK / MIT / BSD |
| 球员检测 | Ultralytics YOLOv8n（AGPL-3.0） | 端侧 Apple Vision / Create ML Object Detection；云端/训练 MMDetection RTMDet → ONNX → Core ML | Apple SDK / Apache-2.0 |
| 姿态估计 | YOLO-pose（AGPL-3.0 提及） | Apple Vision `VNDetectHumanBodyPoseRequest` + 云端 MMPose RTMPose | Apple SDK / Apache-2.0 |
| 羽球检测/追踪 | YOLO 小目标（AGPL-3.0 提及） | 端侧 Create ML Object Detection（`ShuttleDetector.mlpackage` 插槽）+ TrackNetV3 架构自训 | Apple SDK / MIT（架构）+ 自采数据 |
| 回合切分 / 高光 | 启发式占位 | 纯时序事件融合（`EventFusionEngine` / 自研时序模型）+ `main/ai/eval/` 统一评测管线 | Kwils 自研（零 AGPL） |
