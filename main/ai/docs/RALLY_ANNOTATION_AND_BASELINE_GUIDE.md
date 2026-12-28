# Kwils 回合标注规范、切分基线与真数据接入指南（M3 第二批）

> ⚠️ **诚实性声明（测试版 / 合成数据基线）**
> 本文档配套的回合切分规则基线（`rally_signal_rule_baseline_v1`）与默认测试夹具均为**合成数据（`is_synthetic: true`）**，仅用于验证标注校验器、基线算法逻辑与评测闭环在 Linux 下的可复现性，**不代表也不声称任何真实球场实测精度**。在自采 ≥20 场真实球场独立测试集达到 `KWILS_MASTER_DIRECTIVE.md` §3.1 门禁（回合切分 `F1 ≥ 0.85` 且 `license_cleared: true`）前，所有回合切分能力一律保持 **`测试版`（门禁 `BLOCKED`）**。
> 端侧合规路线固定为 **Apple Vision / Create ML + TrackNet（MIT 架构，自采数据自训）**，全程**零 AGPL（无 Ultralytics / YOLOv8）依赖**。

---

## 1. 回合标注格式（`kwils-rally-annotation-v1`）

### 1.1 Schema 与校验器位置

- **JSON Schema（Draft 2020-12）**：`main/ai/eval/schemas/rally_annotation_v1.schema.json`
- **纯 Python 校验器（零第三方依赖）**：`main/ai/eval/annotation_validator.py`
- **一键 CLI 入口**：`main/ai/scripts/validate_rally_annotations.py`
- **合成样例参考**：`main/ai/eval/fixtures/synthetic_rally_annotations_v1.json`

### 1.2 核心字段定义（对齐 M2 `BWFScoreEngine` 与 M3 `eval/metrics.py`）

#### 数据集级（Root）

| 字段 | 必填 | 类型 / 枚举 | 说明 |
| --- | --- | --- | --- |
| `schema_version` | 是 | `"kwils-rally-annotation-v1"` | 固定版本标识 |
| `dataset_id` / `dataset_name` | 是 | 非空字符串 | 数据集唯一 ID 与可读名称 |
| `is_synthetic` | 是 | boolean | 是否合成数据；为 `true` 时门禁强制 `BLOCKED / 测试版` |
| `data_origin` | 是 | `synthetic_fixture` / `kwils_self_captured` / `user_authorized` / `public_commercial_cleared` / `public_research_only` | 来源分类；与 `is_synthetic` 强联动校验 |
| `license_cleared` | 是 | boolean | 商用确权标记；`synthetic` 或 `public_research_only` **禁止**设为 `true` |
| `license_source` | 非合成必填 | 路径字符串 | 指向对应数据集的 `LICENSE_SOURCE.md`（见 `DATASET_PLAN.md`） |
| `real_court_benchmark` | 建议 | boolean | 须严格等于 `not is_synthetic` |
| `sessions` | 是 | 非空数组 | 录像场次列表（`session_id` 全局唯一） |

#### 场次级（`sessions[i]`）

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `session_id` | 是 | 场次唯一标识 |
| `match_type` | 是 | `"singles"` 或 `"doubles"` |
| `duration_sec` | 是 | 视频总时长（秒，`> 0`） |
| `scoring_system` | 否 | 对齐 iOS `BWFScoringPreset`：默认 `target_points=21`、`cap_points=30`、`win_by=2`、`best_of_games=3`（也支持 `15/21`、`11/15` 及 `best_of_games=1`） |
| `initial_games_won` | 片段从第 ≥2 局开始且连续时必填 | `{"A": int, "B": int}`，用于准确校验赛点（`match_point`） |
| `allow_score_gaps` | 否（默认 `false`） | 完整连续比赛填 `false`（强校验逐分连续与 BWF 发球轮换）；抽样片段填 `true` |
| `side_mapping` | 否 | 建议填写 `{"A": "home", "B": "away"}`，对齐 iOS `BWFScoreEngine` 阵营 |
| `rallies` | 是 | 非空回合标注数组（按时间升序、互不重叠） |
| `highlights` | 否 | 可选高光片段数组，可直接被 `main/ai/eval/run_eval.py` 复用评测 |

#### 回合级（`sessions[i].rallies[j]`）

| 字段 | 必填 | 类型 / 约束 | 说明 |
| --- | --- | --- | --- |
| `rally_id` | 是 | 正整数 `>= 1`（场次内唯一） | 回合序号 |
| `start_time` | 是 | 有限数值 `>= 0`（秒） | **发球挥拍击球瞬** |
| `end_time` | 是 | `start_time < end_time <= duration_sec` | **落地 / 下网 / 出界死球瞬** |
| `server` | 是 | `"A"` \| `"B"` | 发球方（非抽样模式下按 BWF 规则自动校验上一回合得分方发球、重发同方发球、新局由上局胜方先发） |
| `server_player` | 否 | 单打 `A1/B1`；双打 `A1/A2/B1/B2` | 具体发球员槽位，前缀须与 `server` 一致 |
| `scorer` | 是 | `"A"` \| `"B"` \| `"let"` | 得分方（`let` 表示重发球，比分不变） |
| `score` | 是 | `{"game": 1..3, "before": {"A":int,"B":int}, "after": {"A":int,"B":int}}` | 强校验单回合得分增量、单局封顶分、未在局胜后继续记分、跨回合连续性 |
| `is_critical_point` | 是 | boolean | 关键分总开关（局点 / 赛点 / 延分客观场景必须标 `true`） |
| `critical_point_tags` | 是 | 去重数组，元素取自 `game_point` / `match_point` / `deuce` / `interval_point` / `clutch` | 与 `is_critical_point` 及 `score.before` 强联动校验；非关键分填 `[]` |
| `strokes` / `reason` / `rally_tags` / `notes` | 否 | 拍数 / 结束原因 / 技战术标签 / 备注 | 便于后续高光筛选与技术分析复用 |

### 1.3 运行校验器与定位错误

```bash
# 校验合成样例标注（默认文本输出，带可定位 JSONPath）
python3 main/ai/scripts/validate_rally_annotations.py \
  main/ai/eval/fixtures/synthetic_rally_annotations_v1.json

# 机器可读 JSON 输出 + 将 warning 视为失败
python3 main/ai/scripts/validate_rally_annotations.py \
  path/to/annotations.json --strict-warnings --json
```

非法标注会返回退出码 `1`，并输出可定位错误（含错误码、JSON 路径、`session_id`、`rally_id` 与实际/预期对比），例如：

- `INVALID_TIME_RANGE` / `RALLY_OVERLAP` / `TIME_EXCEEDS_DURATION`：起止时间非法、重叠或超出视频时长
- `SCORE_DELTA_MISMATCH` / `SCORE_DISCONTINUITY` / `GAME_ALREADY_FINISHED_BEFORE_RALLY`：得分方与比分增量不符、同局跳分或在已决出局胜后继续记分
- `SERVER_ROTATION_MISMATCH` / `NEW_GAME_SERVER_MISMATCH`：违背 BWF 每球得分发球权轮换规则
- `CRITICAL_POINT_FLAG_CONFLICT` / `INVALID_DEUCE_TAG` / `INVALID_MATCH_POINT_FOR_SCORE` / `MISSING_CRITICAL_POINT_MARK`：关键分标记与当前比分状态矛盾或漏标客观局点/赛点/延分
- `SYNTHETIC_CANNOT_BE_LICENSE_CLEARED` / `MISSING_LICENSE_SOURCE`：合成数据误标已确权或真数据缺少 `LICENSE_SOURCE.md`

---

## 2. 回合切分纯 Python 规则基线（`rally_signal_rule_baseline_v1`）

### 2.1 输入信号格式（`kwils-rally-signals-v1`）

基线算法（`main/ai/eval/rally_baseline.py`）仅消费逐帧信号，**严禁读取标注真值**。每帧字段如下（示例见 `main/ai/eval/fixtures/synthetic_rally_signals_sample_v1.json`）：

```json
{
  "t": 12.4,
  "shuttle_visible": true,
  "shuttle_confidence": 0.88,
  "shuttle_speed": 1.32,
  "player_count": 2,
  "player_motion": 0.61
}
```

- 也支持传入归一化坐标 `shuttle_x` / `shuttle_y`（`[0, 1]`），省略 `shuttle_speed` 时自动通过相邻可见帧差分计算归一化速度指数。
- **诚实口径**：`shuttle_speed` 与输出中的 `estimated_peak_speed_index` 均为单目归一化**估算速度指数**，严禁宣传为测速仪实测 km/h。

### 2.2 规则基线核心逻辑（零 AGPL，纯 Python 标准库）

1. **零相位平滑**：对可靠羽球速度指数与球员运动能量做居中滑动平均（`smoothing_window=3`），抑制单帧误检毛刺。
2. **三态滞回状态机（`IDLE -> CANDIDATE -> ACTIVE -> IDLE`）**：
   - 进入候选态要求 `player_count >= 2` 且羽球速度/球员运动达到进入阈值；
   - 须持续活跃 `>= start_sustain_sec`（默认 `0.8s`）才晋升为 `ACTIVE`，过滤死球期随手抛球/捡球干扰；
   - 晋升后将回合起点**回溯**至 `candidate_start_t`，消除确认延迟带来的起点滞后误差；
   - 回合中若羽球因高远球出画或身体遮挡短暂丢失（`<= max_shuttle_occlusion_sec=1.1s`），只要球员保持高强度跑动（`player_motion >= 0.38`）即自动桥接，避免将完整回合切碎；
   - 连续静默达到 `end_grace_sec`（默认 `1.4s`）后闭合回合，并将终点**回切**至最后一个活跃帧（`+ end_padding_sec=0.1s`），避免终点过冲。
3. **后处理**：合并间隔 `<= merge_gap_sec`（默认 `2.0s`，大于 `end_grace_sec=1.4s`，用于桥接短时羽球+运动双丢失而不误并 ≥5s 的回合间死球期）的相邻片段；过滤时长 `< min_rally_duration_sec`（默认 `2.0s`）的瞬时干扰。

### 2.3 Linux 一键复现合成基线评测

```bash
# 运行完整闭环：标注强校验 -> 确定性合成信号 -> 规则基线切分 -> 既有评测管线输出指标与门禁
python3 main/ai/scripts/run_rally_baseline.py \
  --output-predictions main/output/rally_baseline_predictions.json \
  --output-json main/output/rally_baseline_eval_report.json \
  --output-md main/output/rally_baseline_eval_report.md

# 若加 --fail-on-gate，合成数据必然返回退出码 2（门禁 BLOCKED）
python3 main/ai/scripts/run_rally_baseline.py --no-write --fail-on-gate
```

> **已知规则基线局限（待真数据验证与迭代）**：
> - 极短回合（如 `< 2.0s` 的发球直接下网/出界）可能被 `min_rally_duration_sec` 过滤形成 **FN（漏检）**；
> - 死球期持续 `>= 2.0s` 的热身对打或来回传球可能触发 **FP（误检）**；
> - 真实场馆暗光、频闪、多球场背景串扰下的实际 F1、tIoU 与边界误差**目前未知**，必须以自采 20 场真实数据实测为准。

---

## 3. 真数据接入步骤（用户自采 20 场后如何标注、跑评测、看门禁）

### Step 1：按规格录制 20 场并落盘确权

1. 参照 `main/ai/docs/DATASET_PLAN.md` 录制 **≥ 20 场**真实球馆视频：
   - 推荐机位：底线后方居中三脚架、离地 2–3 米，默认 **1080p60**（单打与双打兼顾，覆盖白天/夜场/不同灯光与至少 3 个场馆，每场 ≥ 15 分钟）。
2. 将原始视频放入本地私有目录（已被 `.gitignore` 忽略，**严禁提交原始视频进 Git**）：
   ```text
   main/ai/datasets/kwils_private_20matches/
     ├── LICENSE_SOURCE.md          # 必填：来源、拍摄授权、可商用声明、采集日期、人脸脱敏说明
     ├── videos/                    # 原始录像（.mp4/.mov）
     ├── signals/                   # Step 5 提取的 kwils-rally-signals-v1 JSON
     └── annotations/               # Step 3 导出的 kwils-rally-annotation-v1 JSON
   ```
3. 编写 `LICENSE_SOURCE.md` 明确写清授权与商用结论；无 `LICENSE_SOURCE.md` 不得将 `license_cleared` 设为 `true`。

### Step 2：按“整场隔离”划分开发集与独立测试集

- **严禁**把同一场比赛切一半进调参集、另一半进测试集（否则会因同一机位/光照造成数据泄露）。
- 建议从 20 场中按整场划分：
  - `dev`（15–16 场）：用于训练 TrackNet / 迭代规则阈值或训练时序切分模型；
  - `test`（4–5 场，至少包含单打 + 双打 + 暗光/逆光各 1 场）：**冻结作为独立评测集**，仅用于最终门禁量测，不在其上反复手调阈值。

### Step 3：标注回合（Label Studio / JSON）

1. 在 Label Studio（Apache-2.0）或自研时间轴工具中对每场比赛标注回合起止与计分事件：
   - **起点**：发球球员挥拍击中羽球的瞬间（非抛球准备阶段）；
   - **终点**：羽球落地、触网死球或裁判/球员明显停拍判出界的瞬间；
   - **发球方 / 得分方 / 比分 / 关键分**：可优先导出 Kwils M2 比赛记分事件辅助核对，再人工复核每个回合的 `server`、`scorer`、`score.{game,before,after}`、`is_critical_point`、`critical_point_tags`。
2. 导出为符合 `rally_annotation_v1.schema.json` 的 JSON 文件（如 `test_rally_annotations.json`），头部必须如实填写：
   ```json
   {
     "schema_version": "kwils-rally-annotation-v1",
     "dataset_id": "kwils_private_20matches_test_v1",
     "dataset_name": "Kwils 自采真实球场独立测试集 v1（5 场）",
     "is_synthetic": false,
     "data_origin": "kwils_self_captured",
     "license_cleared": true,
     "real_court_benchmark": true,
     "license_source": "datasets/kwils_private_20matches/LICENSE_SOURCE.md",
     "sessions": [ ... ]
   }
   ```

### Step 4：用校验器 CLI 做强质量门禁（须 0 Error）

```bash
python3 main/ai/scripts/validate_rally_annotations.py \
  main/ai/datasets/kwils_private_20matches/annotations/test_rally_annotations.json \
  --strict-warnings
```

- 必须看到 `[PASS] ... 0 error(s), 0 warning(s)` 才可进入评测；
- 若出现 `[FAIL]`，按输出的 JSON 路径（如 `$.sessions[2].rallies[14].score.after`）与错误码修正标注错误（常见：漏标局点/赛点、时间重叠、发球权记反）后重跑。

### Step 5：用合规模型提取逐帧球速/运动信号

- 使用合规路线导出每场视频的逐帧信号 JSON（`kwils-rally-signals-v1`，`is_synthetic: false`）：
  - **球员检测与运动能量**：Apple Vision（端侧人体检测/姿态）或 MMDetection RTMDet / MMPose RTMPose（Apache-2.0）；
  - **羽球轨迹与归一化速度指数**：自采数据自训的 **TrackNet（MIT 架构）** 或 Create ML `ShuttleDetector`；
  - **红线**：严禁引入 Ultralytics / YOLOv8（AGPL-3.0）代码或转播视频训练的第三方未清权权重。
- 信号采样率建议 ≥ 5 Hz（推荐 10–30 Hz），输出 `test_rally_signals.json`。

### Step 6：一键跑规则基线或新模型评测

**方式 A：评测规则基线（需同时传入真实标注与真实信号）**

```bash
python3 main/ai/scripts/run_rally_baseline.py \
  --ground-truth main/ai/datasets/kwils_private_20matches/annotations/test_rally_annotations.json \
  --signals main/ai/datasets/kwils_private_20matches/signals/test_rally_signals.json \
  --output-predictions main/output/real_rally_baseline_preds.json \
  --output-json main/output/real_rally_baseline_eval.json \
  --output-md main/output/real_rally_baseline_eval.md \
  --fail-on-gate
```

> 安全护栏：对 `is_synthetic: false` 的真实标注集，如果不传 `--signals`，脚本会直接报错拒绝运行，**防止误用合成波形生成伪造的“真实评测报告”**。

**方式 B：评测任意自训时序模型 / 端侧 `EventFusionEngine` 导出结果**

将模型预测结果整理为 `kwils-ai-eval-pred-v1` JSON（`is_synthetic: false`）后直接运行统一评测管线：

```bash
python3 main/ai/scripts/evaluate_all.py \
  --ground-truth main/ai/datasets/kwils_private_20matches/annotations/test_rally_annotations.json \
  --predictions main/output/model_rally_preds.json \
  --output-json main/output/real_model_eval.json \
  --output-md main/output/real_model_eval.md \
  --fail-on-gate
```

### Step 7：如何读报告与判定商用门禁（总指令 §3.1）

查看生成的 Markdown / JSON 报告中的 **第 2 节（总指令 §3.1 指标卡）**、**第 3 节（汇总）** 与 **第 6 节（FP/FN 诊断）**：

| 检查项 | 商用放行要求（`PASS` / 可移除「测试版」） | 未达标时的处理（`BLOCKED` / 保持「测试版」） |
| --- | --- | --- |
| 数据真实性 | `is_synthetic == false` 且 `real_court_benchmark == true` | 合成数据一律 `BLOCKED` |
| 商用授权 | `license_cleared == true` 且附有效 `LICENSE_SOURCE.md` | 未清权/研究数据集一律 `BLOCKED` |
| 回合切分核心指标 | 独立测试集微平均 **`F1 ≥ 0.85`**（默认 `tIoU ≥ 0.5`） | 检查第 6 节 FP/FN 明细：定位高远球切碎、死球误切或短回合漏检，仅在 `dev` 集迭代算法后再在测试集复测 |
| 辅助诊断指标 | 关注 `mean_matched_tiou`、`mean_start_error_sec`、`mean_end_error_sec` | 若 F1 达标但边界误差偏大（如 `> 1.5s`），先优化起点回溯/终点回切或升级时序边界回归模型，避免回放切头切尾 |
| 进程退出码（`--fail-on-gate`） | 退出码 `0`（已评测指标全部 `PASS`） | 退出码 `2`（CI 自动拦截误标“已达标”） |
