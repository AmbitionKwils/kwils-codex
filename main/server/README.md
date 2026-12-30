# Kwils Local MVP Backend

Node.js + Express + TypeScript backend for the Kwils iOS MVP.

## Included

- SQLite persistence using Node 22 built-in `node:sqlite`.
- SMTP email-code registration and password login.
- Password hashing with `scrypt`.
- HS256 JWT authentication.
- Local MOV/MP4 storage under `data/uploads/`.
- Profile, video upload, cloud-video list, community feed, follow graph, posts, likes, comments, and cached official badminton news.
- App-native badminton news article cards with cover images, DeepSeek Chinese localization, and deterministic fallback text when AI localization is unavailable.
- First-stage DeepSeek text-AI gateway for structured review, title, caption, hashtags, and training advice.
- AI job/result persistence with explicit `queued` -> `processing` -> `completed`/`failed` status history. Each job records the authenticated requester as owner, and `GET /api/ai/jobs/:id` is owner-only (a non-owner or unknown id both return `404 AI_JOB_NOT_FOUND`, so ids can't be probed). A job that fails mid-pipeline (e.g. the user's uploaded `videoId` exists but its backing file is missing) is preserved and surfaced both in the failing request's error body under `data.job` (with `jobId`, `failed` status, readable `errorMessage`, and full history) and via `GET /api/ai/jobs/:id`.
- Local video AI pipeline for court detection, metadata-backed framing suggestions, frame-difference video understanding, FFmpeg highlight export, generated covers, authenticated owner-only downloads for both the highlight clip (`GET /api/ai/highlight-clips/:id/file`) and its cover image (`GET /api/ai/highlight-clips/:id/cover`), and community upload cover reuse via `x-highlight-clip-id`.

Storage defaults to local disk under `data/`. When `OSS_*` env vars are present it transparently mirrors uploads, covers and AI highlight exports to **Aliyun OSS**: covers and highlight downloads redirect to OSS, and ffmpeg working copies are rehydrated from OSS on demand. See "Aliyun OSS object storage" below.

## Start From Zero

```bash
cd server
cp .env.example .env
# Replace JWT_SECRET with a long random local-development value.
npm install
npm run typecheck
npm test
npm run dev
```

Health check:

```bash
curl http://127.0.0.1:8787/health
```

Create the QA account:

```bash
curl -X POST http://127.0.0.1:8787/auth/register \
  -H 'content-type: application/json' \
  --data '{"accountNumber":"12345678","password":"YOUR_TEST_PASSWORD","nickname":"Kwils QA"}'
```

## Environment Variables

| Name | Purpose |
| --- | --- |
| `PORT` | HTTP port. Defaults to `8787`. |
| `NODE_ENV` | Use `development` locally. |
| `KWILS_DATA_DIR` | SQLite and local-upload directory. Defaults to `./data`. |
| `JWT_SECRET` | JWT signing secret. Replace before any shared deployment. |
| `JWT_EXPIRES_IN_SECONDS` | Token lifetime. Defaults to 30 days. |
| `UPLOAD_MAX_BYTES` | Maximum upload size. Defaults to 512 MB. |
| `DEEPSEEK_API_KEY` | Optional server-only DeepSeek key for text AI. |
| `DEEPSEEK_BASE_URL` | Optional DeepSeek API base URL. |
| `DEEPSEEK_MODEL` | Optional approved DeepSeek model. |
| `GEMINI_API_KEY` | Optional server-only Gemini key for cloud-coach report and highlight-caption generation. |
| `GEMINI_MODEL` | Gemini model name; defaults to `gemini-2.0-flash`. |
| `GEMINI_TIMEOUT_MS` | Gemini timeout; defaults to 12 seconds. |
| `AMD_API_KEY` | Optional server-only AMD Token Factory key. Read only by the server runtime; never add it to the app, repository, or logs. |
| `AMD_BASE_URL` | AMD OpenAI-compatible API base URL; defaults to `https://developer.amd.com.cn/radeon/api/v1`. |
| `AMD_MODEL` | AMD model; defaults to `DeepSeek-V4-Flash`. |
| `AMD_TIMEOUT_MS` | AMD timeout; defaults to 12 seconds. |
| `AMD_DAILY_BUDGET_PTS` | Daily AMD request budget, reserved in SQLite by Beijing calendar day; defaults to 4 pts to leave 1 pt from the 5 pt daily allowance. |
| `AMD_MAX_CALL_COST_PTS` | Worst-case points reserved before each uncached AMD request; defaults to 1 pt. |
| `ADAPTION_API_KEY` | Optional server-only Adaption Labs key. Read only by the server runtime; never add it to the app, repository, or logs. |
| `ADAPTION_BASE_URL` | Adaption OpenAI-compatible API base URL; defaults to `https://api.prod.adaptionlabs.ai/api/v1`. |
| `ADAPTION_MODEL` | Adaption model; defaults to `deepseek-v4.1-flash-1017`. |
| `ADAPTION_TIMEOUT_MS` | Adaption timeout; defaults to 12 seconds. |
| `ADAPTION_CREDITS_CAP` | Cumulative Adaption Credits reservation ceiling; defaults to 900 to leave 100 Credits from the 1000-Credit balance. |
| `ADAPTION_MAX_CALL_COST_CREDITS` | Worst-case Credits reserved before each uncached Adaption request; defaults to 1. |
| `CLOUD_COACH_MONTHLY_CAP_CENTS` | Monthly cloud-coach spend ceiling in cents; defaults to 900 ($9). |
| `CLOUD_COACH_MAX_CALL_COST_CENTS` | Worst-case amount reserved before each uncached Gemini request; defaults to 9 cents. Gemini is attempted after AMD and Adaption when either is unconfigured, out of budget, or fails. |
| `BADMINTON_NEWS_FEED_URL` | Approved HTTPS RSS source. Defaults to the official Badminton Asia feed. |
| `BADMINTON_NEWS_TIMEOUT_MS` | News-source timeout. Defaults to 8 seconds. |
| `BADMINTON_NEWS_CACHE_TTL_MS` | News cache lifetime. Defaults to 5 minutes. |

## Data

The schema is in [`schema.sql`](schema.sql). Local runtime files are ignored by Git:

```text
server/data/kwils.sqlite
server/data/uploads/
```

## API

See [`API.md`](API.md).

## Aliyun OSS object storage

Set these in `server/.env` (names only — never commit real secrets):

| Var | Required | Notes |
|---|---|---|
| `OSS_REGION` | yes | e.g. `oss-cn-hangzhou` |
| `OSS_ACCESS_KEY_ID` / `OSS_ACCESS_KEY_SECRET` | yes | RAM user scoped to the bucket (`oss:PutObject` / `oss:GetObject` / `oss:DeleteObject`) |
| `OSS_BUCKET` | yes | your bucket name |
| `OSS_ENDPOINT` | no | custom/internal endpoint; on ECS use the VPC internal endpoint for free, fast transfer |
| `OSS_PUBLIC_BASE_URL` | no | CDN/custom delivery domain; if empty, signed URLs (1h) are used |

Object layout: `uploads/<file>`, `video-covers/<file>`, `ai-exports/<file>`. When all four required vars are set, `/health` reports `ossConfigured: true`; uploads/covers/AI exports mirror to OSS, and `GET /videos/:id/cover`, `GET /api/ai/highlight-clips/:id/file`, `GET /api/ai/highlight-clips/:id/cover` `302`-redirect to OSS. ffmpeg working copies are rehydrated from OSS when a local file is missing. With the vars unset, everything stays on local disk (default), so tests and local dev are unaffected. No iOS change is needed — `URLSession`/`AsyncImage` follow the redirect.

Smoke test after configuring and restarting the server:

```bash
curl -s http://127.0.0.1:8787/health        # expect "ossConfigured": true
# After a logged-in upload, confirm the cover redirects to OSS (-I shows the 302 Location):
curl -sI -H "Authorization: Bearer <token>" http://127.0.0.1:8787/videos/<videoId>/cover
```

## Deploy to Aliyun ECS

1. DNS: point `api.<your-domain>` to the ECS public IP.
2. On the ECS: install Node 22 + `ffmpeg`/`ffprobe`; `git pull`; `cd server && npm ci && npm run build`.
3. Create `server/.env` with production values (`JWT_SECRET` = strong random, `DEEPSEEK_API_KEY`, `OSS_*`, `KWILS_DATA_DIR=/var/lib/kwils`). Never commit it.
4. Run `node dist/index.js` under a process manager (pm2 or a systemd unit) so it restarts on boot/crash.
5. Reverse proxy (nginx/Caddy) terminates TLS on 443 → `localhost:8787`; set `client_max_body_size 512m;` (nginx) so large uploads aren't rejected at the proxy.
6. Point the iOS Release build's `KWILSAPIBaseURL` (`Info-Release.plist`) to `https://api.<your-domain>` and rebuild.

## Production Boundary

- Deploy behind HTTPS only.
- Replace the local storage provider with an approved object-storage adapter.
- Replace the development JWT secret and add secret management.
- Add content moderation, quota enforcement, refresh tokens, and account recovery before public rollout.
- Review privacy terms before enabling any paid AI provider.
- Video AI is currently a local, explainable MVP. It does not call a third-party video model; long-rally, smash, defensive-counter, and celebration recognition are emitted as explainable local candidates or `not_detected` states from frame-motion evidence, and still require an approved pose/ball-tracking model for final semantic confirmation.
- Cloud coach endpoints are `POST /api/ai/cloud-coach/post-match-report` and `POST /api/ai/cloud-coach/highlight-caption`. Both use the server-only Gemini key, persist a 24-hour result cache, and reserve the configured worst-case call amount in a monthly SQLite ledger before calling Gemini. The default 9-cent reservation permits at most 100 uncached calls per month; no key, exhausted budget, or provider/response errors return a local template. This is a conservative request-budget ceiling, not provider invoice reconciliation.
