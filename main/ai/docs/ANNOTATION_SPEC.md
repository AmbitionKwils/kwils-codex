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
```json
{"rally_id": 7, "start_time": 60.1, "end_time": 88.7, "strokes": 14, "winner": "A", "reason": "对方下网"}
```
