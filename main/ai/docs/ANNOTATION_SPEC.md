# 标注格式规范

## 羽球检测 (shuttlecock)
```json
{"frame_id": 1024, "x": 0.523, "y": 0.318, "visibility": 1, "confidence": 0.0, "occluded": false}
```
visibility: 0 不可见 / 1 可见 / 2 部分遮挡。坐标归一化(0..1)。

## 球场识别 (court)
```json
{"four_corners": [[x,y],[x,y],[x,y],[x,y]], "court_lines": [...], "singles_boundary": [...], "doubles_boundary": [...], "net_line": [[x,y],[x,y]]}
```

## 球员检测 (player)
```json
{"player_id": "A1", "bbox": [x,y,w,h], "side": "near|far", "team": "A|B", "pose_keypoints": [[x,y,score], ...]}
```

## 高光 (highlight)
```json
{"start_time": 122.4, "end_time": 142.4, "highlight_type": "杀球", "confidence": 0.0, "user_marked": true, "ai_recommended": false}
```

## 回合 (rally)

正式标注规范以 **`main/ai/eval/schemas/rally_annotation_v1.schema.json`**（`kwils-rally-annotation-v1`）为准，配套纯 Python 校验器 CLI：`python3 main/ai/scripts/validate_rally_annotations.py <file.json>`。详版字段定义、BWF 记分联动规则与 20 场真数据接入流程见 `main/ai/docs/RALLY_ANNOTATION_AND_BASELINE_GUIDE.md`。

单条回合标注示例（必填：回合起止、发球方、得分方、比分、关键分标记）：

```json
{
  "rally_id": 7,
  "start_time": 60.1,
  "end_time": 88.7,
  "server": "A",
  "server_player": "A1",
  "scorer": "A",
  "score": {
    "game": 1,
    "before": {"A": 20, "B": 19},
    "after": {"A": 21, "B": 19}
  },
  "is_critical_point": true,
  "critical_point_tags": ["game_point"],
  "strokes": 14,
  "reason": "对方下网"
}
```

> 兼容说明：`main/ai/eval/metrics.py` 同时兼容 `scorer`（v1 规范）与旧版简化字段 `winner`，但新采集的真实球场回合标注集必须按 `kwils-rally-annotation-v1` 通过校验器 0 Error 检查后再入库评测。
