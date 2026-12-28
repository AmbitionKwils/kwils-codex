# Capture × AI 集成说明

## iOS 调用(Features/CaptureService.swift: VisionService)
- `VisionService.shared.detectCourt() / detectPlayers() / detectShuttlecock() / generateHighlights() / segmentRallies()`
- `backend`: `.mock`(默认)→ `.coreML` → `.cloud`,切换不改 UI。

## HUD 数据流
- 球场线 ← detectCourt().corners(电光青)
- 球员框 ← detectPlayers()(智能跟随已用 Vision 实时)
- 球路 ← detectShuttlecock() / 端侧 VNDetectTrajectoriesRequest(高光绿)
- 竖屏安全框 ← AICropSheet / detect 结果

## 录像→回放
- 结束录像 → 高光时间点 → `replayService.generateReplay()` → `/api/replay/generate` → 轮询 `/status/:id` → ReplayGeneratingPage 流光进度。

## 录像数据
- `recordingService`(现 AppStore.addRecording/recordings)写 metadata + 封面;录像库读取本地;同步走 videos API。
