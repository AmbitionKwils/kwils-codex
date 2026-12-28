# Kwils MVP API

Base URL for local development:

```text
http://127.0.0.1:8787
```

Successful JSON responses use:

```json
{ "success": true, "data": {}, "requestId": "uuid" }
```

Failures use:

```json
{
  "success": false,
  "error": { "code": "INVALID_REQUEST", "message": "..." },
  "requestId": "uuid"
}
```

Protected endpoints require:

```text
Authorization: Bearer <jwt>
```

## Authentication

### `POST /auth/register/code`

Sends a six-digit registration code to the user's email address through the configured SMTP sender.

```json
{ "email": "player@example.com" }
```

### `POST /auth/register`

```json
{ "email": "player@example.com", "password": "KwilsTest123", "nickname": "Kwils QA", "code": "123456" }
```

### `POST /auth/login`

```json
{ "email": "qa@kwils.local", "password": "KwilsTest123" }
```

## User

### `GET /user/profile`

Returns nickname, email, video count, post count, and like count.

## Videos

### `GET /videos`

Returns the authenticated user's uploaded-video metadata.

### `POST /videos/upload`

Send raw MOV or MP4 bytes.

```text
Content-Type: video/quicktime
x-video-title: URL-encoded title
x-court-name: URL-encoded court name
x-video-duration: seconds
x-highlight-clip-id: optional exported AI highlight clip uuid
```

The local provider stores bytes under `server/data/uploads/`. When `x-highlight-clip-id` points to the authenticated user's exported AI highlight and that highlight has a local cover file, the upload copies that selected AI cover into `server/data/video-covers/` so the community post uses the same cover the user chose in the AI editing flow. Otherwise, the server attempts to extract a first-frame JPEG cover using local `ffmpeg`. If cover extraction fails because `ffmpeg` is unavailable or the file is not decodable, upload still succeeds and the response returns `hasCover: false` plus `coverPath: null`.

### `GET /videos/:id/cover`

Returns the generated JPEG cover for a local uploaded video. If no cover exists, returns `VIDEO_COVER_NOT_FOUND` with a friendly 404 instead of crashing. Community waterfall cards use this path when a post includes a video.

## Community

### `GET /community/feed`

Returns posts newest first, including current-user like state, favorite state, author-follow state, and optional video cover metadata:

```json
{
  "videoId": "uploaded-video-uuid-or-null",
  "hasVideoCover": true,
  "videoCoverPath": "/videos/uploaded-video-uuid/cover"
}
```

### `GET /community/following/feed`

Returns newest posts only from users the current user follows. Empty means the user has not followed anyone with posts yet.

### `GET /community/users`

Returns real registered users other than the current user, including `postCount` and `isFollowing`.

### `POST /community/users/:id/follow`

Toggles follow/unfollow for another user. Self-follow returns `SELF_FOLLOW_NOT_ALLOWED`.

### `GET /community/news`

Returns the latest badminton-news items from the configured approved RSS source. The local server defaults to the official [Badminton Asia](https://badmintonasia.org/feed/) RSS feed, caches successful responses for five minutes, and returns a friendly `NEWS_UNAVAILABLE` error when the upstream source cannot be reached and no cached response exists.

When `DEEPSEEK_API_KEY` is configured, the backend asks DeepSeek to translate the source title/summary into Simplified Chinese and write a short in-app article. If DeepSeek is unavailable, the endpoint falls back to deterministic local wording and still returns a friendly app-native card instead of failing the whole community feed.

The response includes app-native article fields so the iOS community can open an internal article sheet instead of a browser:

```json
{
  "id": "news-id",
  "title": "Original source title",
  "localizedTitle": "中文展示标题",
  "source": "Badminton Asia",
  "url": "https://source.example/item",
  "publishedAt": "2026-06-02T00:00:00.000Z",
  "summary": "Original summary",
  "localizedSummary": "中文摘要",
  "articleBody": "App 内文章正文摘要",
  "imageURL": "https://source.example/cover.jpg"
}
```

### `POST /posts`

```json
{
  "title": "今天接杀更稳了",
  "content": "本地录像回看后，准备继续练第三拍。",
  "category": "比赛复盘",
  "videoId": "optional-uploaded-video-uuid"
}
```

### `GET /posts/:id`

Returns a post and its comments.

### `POST /posts/:id/like`

Toggles the current user's like.

### `POST /posts/:id/favorite`

Toggles the current user's favorite/bookmark state and returns the updated post with `favorites` and `favorited`.

### `POST /posts/:id/comment`

```json
{ "content": "下一场继续录。" }
```

## Optional Text AI

- `POST /api/ai/review-summary`
- `POST /api/ai/video-title`
- `POST /api/ai/community-caption`
- `POST /api/ai/training-text-assistant`

`training-text-assistant` is the first-stage iOS → backend → DeepSeek structured result endpoint:

```json
{
  "trainingText": "今天双打反手失误多，防守接杀经常顶不到位。",
  "videoType": "训练复盘",
  "tags": ["双打", "反手"],
  "style": "真实球场笔记"
}
```

It returns:

```json
{
  "jobId": "6f1301f6-78aa-41cc-83b8-a7080f42b5d6",
  "jobStatus": "completed",
  "review": {
    "summary": "...",
    "problems": ["..."],
    "suggestions": ["..."],
    "nextTrainingFocus": "..."
  },
  "title": "...",
  "caption": "...",
  "hashtags": ["..."],
  "trainingAdvice": ["..."]
}
```

The text AI routes create a row in `ai_jobs`, record status events in `ai_job_events`, and store successful model output in `ai_results`.
The extra `jobId` and `jobStatus` fields let the app trace a DeepSeek call without changing the existing text result fields.
These routes remain optional and require an approved server-only DeepSeek key.

## Media Sync / App AI Jobs

### `POST /media/sync`

The iOS app syncs local media workbench state to the Node backend. AI job rows include `updatedAt`; the server uses it to reject stale local rows when a newer admin operation already changed the same job.

Asset rows include real recording-session metadata for admin recordings:

```json
{
  "assets": [
    {
      "id": "asset-uuid",
      "title": "4K 多机位训练",
      "courtName": "青岛羽羽中心 · 8号场",
      "durationSeconds": 366,
      "byteSize": 42000,
      "uploadState": "pending",
      "aiState": null,
      "highlightCount": 0,
      "remoteVideoId": null,
      "createdAt": "2026-06-20T14:00:00Z",
      "resolution": "2160p",
      "frameRate": 60,
      "sessionState": "failed",
      "cameraSlotIds": ["wide", "tele"],
      "activeSlotId": "tele",
      "captureMode": "match",
      "failureReason": "网络中断"
    }
  ]
}
```

`cameraSlotIds` is stored as JSON in `media_assets.camera_slot_ids`; the admin recordings page parses it back into slot counts and active-slot display. Missing metadata remains nullable for older App payloads.

### `GET /media/jobs`

Returns the authenticated user's media AI jobs for App refresh after admin retry/cancel actions.

```text
Authorization: Bearer <jwt>
```

Example response:

```json
{
  "success": true,
  "data": {
    "jobs": [
      {
        "id": "job-uuid",
        "type": "shuttle_track",
        "asset_id": "asset-uuid",
        "asset_title": "周三双打训练回放",
        "provider_id": "deepseek",
        "model_name": "kwils-shuttle-v0.1",
        "executed_locally": 0,
        "state": "queued",
        "progress": 0,
        "cost_estimate": 0.03,
        "retry_count": 1,
        "error": null,
        "created_at": "2026-06-20T08:00:00Z",
        "updated_at": "2026-06-20T09:00:00Z"
      }
    ]
  },
  "requestId": "..."
}
```

The route is owner-only: unauthenticated requests return `401`, and jobs owned by other users are not included.

## Local Video AI

These endpoints run against a real uploaded video record. Send a `videoId` returned by `POST /videos/upload`:

- `POST /api/ai/court-detect`
- `POST /api/ai/framing-suggestion`
- `POST /api/ai/video-analyze`
- `POST /api/ai/auto-edit`
- `GET /api/ai/highlight-clips/:id/file`
- `GET /api/ai/highlight-clips/:id/cover`
- `GET /api/ai/jobs/:id`

```json
{
  "videoId": "uploaded-video-uuid",
  "localRecordingId": "optional-ios-local-uuid",
  "targetDurationSeconds": 15,
  "title": "双打防守反击 AI 高光",
  "filterStyle": "match"
}
```

`targetDurationSeconds` is optional and accepts `15`, `30`, or `60`. If the source video is shorter than the requested length, the backend exports the full available clip instead of padding fake content.

The server uses local `ffprobe` / `ffmpeg` processing for the minimum usable AI pipeline:

- court detection: samples frames and estimates green/blue court-like bounds.
- framing suggestion: derives center, coverage, pan/tilt, and suggestions from court detection, returning both `metadata` and `courtBounds` so clients can project the estimated court region onto the real video frame.
- video analysis: samples frames, calculates motion intensity, returns `motionPeaks`, `eventCandidates`, `generatedTags`, `videoSummary`, and writes `highlight_candidate` plus optional `long_rally_candidate` segments. Long-rally, smash, defensive-counter, and celebration recognition are local explainable candidates (`candidate` / `not_detected`) derived from motion peaks, consecutive high-motion spans, and post-peak slowdown; they still need a pose/ball-tracking model for final semantic confirmation.
- auto edit: chooses the export window around the strongest local motion peak, exports a local MP4 highlight and JPG cover under `server/data/ai-exports/`, then writes `highlight_clips`. It applies the match-style color filter and burns in a generated title overlay when the server-side renderer is available.
- highlight download: returns the exported MP4 bytes so iOS can save the AI clip into the local recording library and then upload/publish it as a real community video.
- highlight cover: returns the exported cover image inline (`image/jpeg`, or `image/png` if the renderer produced a PNG) so iOS can show the AI highlight thumbnail. Ownership is enforced exactly like the file endpoint: a non-owner, an unknown clip, an unexported clip, or a clip without a cover all return `404 HIGHLIGHT_CLIP_COVER_NOT_FOUND` (no existence leak); a missing on-disk cover returns a stable `404 HIGHLIGHT_CLIP_COVER_FILE_NOT_FOUND`.

Each request creates an `ai_jobs` row, records `queued` -> `processing` -> final status events in `ai_job_events`, and stores completed output in `ai_results`. Video-derived rows are also stored in `video_segments` or `highlight_clips`.

Example `court-detect` success:

```json
{
  "success": true,
  "data": {
    "videoId": "4fe8f1f9-3645-45ac-b452-d3ba4944e676",
    "metadata": { "width": 1920, "height": 1080, "durationSeconds": 2.9, "frameCount": 87 },
    "courtBounds": { "x": 648, "y": 0, "width": 612, "height": 1080 },
    "confidence": 0.379,
    "isCourtLikelyVisible": true,
    "jobId": "080d237a-10fc-4e6e-9f4d-e5420c98047b",
    "jobStatus": "completed",
    "limitation": "这是本地可解释视觉启发式，不等同于专业球场分割模型。"
  },
  "requestId": "..."
}
```

If the video has not been uploaded or the local file is missing, the route returns a friendly error such as `VIDEO_NOT_FOUND` / `VIDEO_FILE_NOT_FOUND`; it does not crash or return a fake successful result.

Example `framing-suggestion` success:

```json
{
  "success": true,
  "data": {
    "videoId": "4fe8f1f9-3645-45ac-b452-d3ba4944e676",
    "metadata": { "width": 1920, "height": 1080, "durationSeconds": 2.9, "frameCount": 87 },
    "courtBounds": { "x": 648, "y": 0, "width": 612, "height": 1080 },
    "isCentered": true,
    "isCourtFullyInFrame": false,
    "coverage": 0.319,
    "pan": "hold",
    "tilt": "hold",
    "suitableForHighlights": true,
    "suggestions": ["球场已经基本居中，可以作为高光片段。"],
    "jobId": "d2b6ad9f-8f79-41d7-8c90-e97a5ce92765",
    "jobStatus": "completed"
  },
  "requestId": "..."
}
```

When a job row has already been created and the pipeline then fails (for example the user's own `videoId` exists but its backing file is missing), the failed `ai_jobs` row is preserved with a `failed` event so its history is `queued` -> `processing` -> `failed`. The HTTP response keeps the original status code and `error.code`, and additionally carries the failed job under `data.job`, so the client gets the `jobId`, the `failed` status, a stable readable `errorMessage`, and the full `statusHistory` without a second round-trip, and can still follow up via `GET /api/ai/jobs/:id`:

```json
{
  "success": false,
  "error": { "code": "VIDEO_FILE_NOT_FOUND", "message": "本地视频文件不存在，无法运行视频 AI。" },
  "data": {
    "job": {
      "id": "1c0e0d2a-1f0e-4a3b-9c7e-7a1d9b2f8e10",
      "kind": "video_analyze",
      "status": "failed",
      "errorMessage": "本地视频文件不存在，无法运行视频 AI。",
      "statusHistory": [
        { "status": "queued", "message": null, "createdAt": "..." },
        { "status": "processing", "message": null, "createdAt": "..." },
        { "status": "failed", "message": "本地视频文件不存在，无法运行视频 AI。", "createdAt": "..." }
      ]
    }
  },
  "requestId": "..."
}
```

`GET /api/ai/jobs/:id` returns the current job, its original input, `statusHistory`, the stored result when one exists, and any error message. Every AI job persists the authenticated requester as its owner (`userId`), and this endpoint is **owner-only**: a job that belongs to a different user — or an unknown job id — returns the same `404 AI_JOB_NOT_FOUND`, so job ids cannot be probed across accounts. The owner sees the full `statusHistory` (`queued` -> `processing` -> `completed`/`failed`).

Example job status history (owner request):

```json
{
  "id": "080d237a-10fc-4e6e-9f4d-e5420c98047b",
  "kind": "auto_edit",
  "status": "completed",
  "statusHistory": [
    { "status": "queued", "message": null, "createdAt": "..." },
    { "status": "processing", "message": null, "createdAt": "..." },
    { "status": "completed", "message": null, "createdAt": "..." }
  ],
  "result": { "videoId": "...", "clip": { "status": "exported" } }
}
```

Example highight download:

```text
GET /api/ai/highlight-clips/de0c626d-9b7d-4729-b860-7b7829baf2e8/file
Accept: application/octet-stream
```

Example highlight cover (served inline for thumbnails):

```text
GET /api/ai/highlight-clips/de0c626d-9b7d-4729-b860-7b7829baf2e8/cover
Accept: image/jpeg
```

The iOS app uses this file endpoint after `auto-edit` to:

1. download the generated MP4,
2. save it under the app's local `KwilsVideos` directory,
3. add it to the local recording library as an AI highlight,
4. sync it through `POST /videos/upload` when online,
5. publish a real community post with the synced video id.
