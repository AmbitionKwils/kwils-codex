# Kwils Local Highlight Export

## Product state

The iOS app supports explicit, local-only highlight export for videos recorded or imported by the user.

- AI highlight timestamps are still deterministic Beta demo data.
- Export is real and runs locally with AVFoundation.
- The original recording is preserved.
- The exported clip stays in the app sandbox until the user opens the system share panel.
- The app does not upload videos, call an AI provider, or choose a sharing destination.

## Local flow

```text
local recording
  -> AI Beta demo timestamp
  -> validate source video and bounded time range
  -> AVAssetExportSession.timeRange
  -> app sandbox clip file
  -> user taps system ShareLink
  -> user chooses a system share destination
```

`LocalHighlightExporter` rejects missing local files, demo-only recordings, missing video tracks, invalid ranges, ranges outside the source video, and clips longer than 60 seconds.

## Future server mapping

Server-side clipping is not connected. If a future approved backend needs equivalent FFmpeg processing, keep the range bounded and derive every path from server-owned task metadata:

```bash
ffmpeg -ss "$START_SECONDS" -i "$INPUT_PATH" \
  -t "$DURATION_SECONDS" \
  -map 0:v:0 -map 0:a? \
  -c:v libx264 -preset medium -crf 20 \
  -c:a aac -movflags +faststart \
  "$OUTPUT_PATH"
```

Required server guards before running a command:

- Authenticate the user and authorize access to the source video.
- Reject shell-provided paths and unvalidated numeric input.
- Enforce `0 <= start`, `0 < duration <= 60`, and `start + duration <= source duration`.
- Keep originals private and write generated clips to task-scoped storage.
- Record task status and surface failures to the client.
- Do not invoke paid AI APIs or external storage without explicit approval.

## Verification

1. Generate or import a local video.
2. Run the local AI Beta demo from the recording review screen.
3. Open a highlight timestamp preview.
4. Tap `导出本机高光片段`.
5. Confirm the state changes from `待导出` to `导出中` to `已就绪`.
6. Tap `打开系统分享面板`.
7. Confirm the system sheet receives a video file.
8. Delete the source recording and verify registered exported clips are removed.
