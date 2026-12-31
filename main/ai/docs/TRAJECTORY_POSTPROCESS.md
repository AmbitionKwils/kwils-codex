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

## 从轨迹生成回合候选（测试版）

在 `main/ai` 下可用合成坐标复现调用。

```python
from eval.trajectory_postprocess import postprocess_trajectory
from eval.trajectory_rally import segment_rallies_from_trajectory

synthetic = [(i, 20.0, i * 6.0, 0.9) for i in range(10, 30)]
track = postprocess_trajectory(synthetic)
candidates = segment_rallies_from_trajectory(track.points, fps=10)
assert [(r.start_time, r.end_time) for r in candidates] == [(1.0, 3.0)]
```

输入使用单机位、从零计数的恒定帧率时间轴。上游负责置信度过滤。只比较有坐标的非插值观测，默认两次观测之间最多允许缺失 0.45 秒，位移至少 2 像素才记为一次活动。相邻活动区间之间的空白超过 0.45 秒就切开。每段至少有两次活动，首尾跨度至少 2 秒。输出沿用评测模块的 `RallySegment`，秒区间为左闭右开，从首个活动帧到末个活动帧的下一帧，不补休息时间。

轨迹没有球员运动信号，因此独立于 `rally_baseline.py` 的多信号规则，不填球员数据、不估球速。阈值受帧率、画面分辨率和机位影响，捡球可能误入候选，长时间遮挡可能拆散回合。`tests/test_trajectory_rally.py` 仅用合成数据验证逻辑，没有真实球场 F1，发布门禁保持 BLOCKED。

## 从轨迹生成击球事件候选（测试版）

在 `main/ai` 下用合成轨迹验证。可传入单个回合的轨迹切片，保留原始帧号。

```python
from eval.trajectory_hits import detect_hits_from_trajectory
from eval.trajectory_postprocess import postprocess_trajectory

synthetic = [(i, 6 * abs(i - 30), 5, 0.8) for i in range(20, 41)]
hit, = detect_hits_from_trajectory(postprocess_trajectory(synthetic).points, fps=10)
assert (hit.frame, hit.timestamp_sec, hit.badge) == (30, 3.0, "测试版")
```

沿用恒定帧率时间轴，只比较连续实测点。缺帧、缺坐标、插值或低于默认置信门槛的观测会中断窗口。默认每步至少移动 2 像素。三点形成至少 90° 的转向时取转折帧，四点中间一步位移至少为两侧各自的两倍时取该步结束帧。两者同时触发时采用转向证据。相距不足 0.12 秒的候选保留置信度较高者，已知优先于未知，同分保留较早者。

`confidence` 取证据窗口中最低的检测置信度，任一点未提供分数则为 `None`。击球是否真实发生仍未知，空列表仅表示证据不足。画面抖动、落地反弹可能误报，平滑和遮挡可能掩盖击球。仅判断相对像素位移峰值，不输出球速。合成测试没有提供真实击球准确率或置信度校准。

### 将单机位候选传给回放

仅在帧号从主会话零点开始、与回放视频对齐时使用。分析生产方可调用 `hit.replay_event(session_id)`，其中 `session_id` 为当前会话的 `UUID`。将返回的字典按 `eventId` 合并进该场 `metadata/analysis.json` 的 `events`，保留原有记分、回合等事件。同一场同一帧会得到相同的事件 ID。不要混入其他机位或从零重新编号的片段。

播放器只读取同场、来源为 `shuttle_provider` 且带有 `metadata.hit_candidate = "trajectory_v1"` 的 `shuttle_detected` 事件。导出函数不写文件，当前没有自动运行 Python 检测或同步到手机的任务。没有这些事件时播放器显示空状态。

## 验证范围与限制

`main/ai/tests/test_trajectory_postprocess.py` 使用内嵌的合成坐标序列，仅验证漏检插值、长缺口保留断开、离群与低置信过滤、空输入、全漏检和输入帧顺序校验。没有授权真实视频数据集，也没有实测精度、真实机位表现或球速指标。本实现是测试版后处理基线，不能据此声称能准确还原轨迹或落点。

实现仅依赖 Python 3 标准库。中值滤波、移动平均和线性插值都是可直接实现的通用信号处理步骤；本基线选择可解释的移动平均和线性插值，避免额外依赖与许可证审计负担。
