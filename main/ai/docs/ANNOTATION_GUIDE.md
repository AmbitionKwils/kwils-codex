# 标注指南(CVAT 视觉 + Label Studio 时间段)

格式 JSON 见 ANNOTATION_SPEC.md;本文是操作流程。

## 工具分工
- **CVAT**:逐帧标球(点)、球员框、球场四角/边线、姿态关键点。
- **Label Studio**:回合时间段、高光时间段 + 类型标签(杀球/防守/多拍/救球…)。

## 流程
1. `scripts/extract_frames.py` 抽帧 → CVAT 导入。
2. 球:每帧标一个点(visible/occluded/blurred);快球漏帧标 visible=false。
3. 球场:每个机位标 1 帧四角 + 边线(网/中线/发球线/单双打边线),保存为模板。
4. 球员:框 + side/team;姿态用 RTMPose 预标 → 人工修正。
5. 回合/高光:Label Studio 标时间段 + 类型。
6. 导出:`convert_to_yolo.py` / `convert_to_coco.py` → `datasets/processed/<task>`。
7. `split_dataset.py` 划分 train/val/test → `datasets/splits`。

## 质量要求
- 球标注 ≥95% 帧覆盖;球场覆盖率目标 ≥96%;每类高光 ≥200 段起。
