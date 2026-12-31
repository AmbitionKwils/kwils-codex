# 羽毛球轨迹后处理基线（测试版）

`main/ai/eval/trajectory_postprocess.py` 是标准库实现的轨迹清洗基线，接收递增帧号的 `(frame, x, y, confidence)` 检测和 `None` 漏检，返回逐帧 `TrajectoryPoint` 以及 `TrajectoryQuality`。`None` 占用序列中的下一帧号；显式帧号之间未给出的帧会在输出中补齐为空值。

处理顺序为低置信过滤、速度突变过滤、短缺口线性插值和分段移动平均平滑。低置信检测和离群检测按缺失帧处理；只有两侧都有保留观测且中间缺口不超过 `max_gap_frames` 时才插值，长缺口继续保持 `x/y=None`。平滑只处理有效点，保留置信度并且不跨过缺失帧。阈值均由 `TrajectoryPostprocessConfig` 控制。速度阈值是图像像素/帧的启发式门槛，不是球速估计或羽球运动模型。

质量指标口径：

- `raw_detections`：输入中非 `None` 的坐标检测数。
- `retained_detections`：置信度与速度过滤后保留的原始检测数，不含插值点。
- `interpolated_frames`：成功线性插值的帧数。
- `outlier_detections` / `low_confidence_detections`：各过滤器移除的原始检测数。
- `frame_count`：从首个输入帧到末个输入帧的含首尾跨度。
- `coverage`：`(retained_detections + interpolated_frames) / frame_count`；空输入为 `0.0`。

## 验证范围与限制

`main/ai/tests/test_trajectory_postprocess.py` 使用内嵌的合成坐标序列，仅验证漏检插值、长缺口保留断开、离群与低置信过滤、空输入、全漏检和输入帧顺序校验。没有授权真实视频数据集，也没有实测精度、真实机位表现或球速指标。本实现是测试版后处理基线，不能据此声称能准确还原轨迹或落点。

实现仅依赖 Python 3 标准库。中值滤波、移动平均和线性插值都是可直接实现的通用信号处理步骤；本基线选择可解释的移动平均和线性插值，避免额外依赖与许可证审计负担。
