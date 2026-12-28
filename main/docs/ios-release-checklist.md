# Kwils iOS TestFlight / App Store Release Checklist

This checklist covers the native app in `ios/KwilsApp` and the text AI gateway in `server`.

## 1. Bundle ID

- [ ] Confirm `PRODUCT_BUNDLE_IDENTIFIER` is the final App Store Connect identifier. The current value is `com.kwils.app`.
- [ ] Confirm the App Store Connect app record, provisioning profiles, and Xcode signing team use the same Bundle ID.
- [ ] Increment `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` for each uploaded archive.

## 2. Signing & Capabilities

- [ ] Select the correct Apple Developer team.
- [ ] Verify automatic or manual signing for both Debug and Release.
- [ ] Review enabled capabilities. Do not add cloud, push, payment, or background capabilities until the related product feature is real.
- [ ] Archive with the Release configuration before TestFlight upload.

## 3. App Icon

- [ ] Review the generated `AppIcon` asset catalog and replace it if a final brand icon is approved.
- [ ] Check icon rendering on an iPhone and iPad simulator.
- [ ] Confirm no placeholder, transparent background, or debug mark remains.

## 4. Launch Screen

- [ ] Review the generated launch screen on a physical device.
- [ ] Keep launch behavior fast and static. Do not add claims that imply unavailable AI video processing.
- [ ] Confirm the launch screen does not expose internal endpoints or environment labels.

## 5. Privacy Manifest And User Notice

- [ ] Keep `Kwils/Support/PrivacyInfo.xcprivacy` bundled in the app.
- [ ] Confirm `UserDefaults` usage remains covered by the `CA92.1` required-reason declaration.
- [ ] Review App Store Connect privacy answers against actual behavior.
- [ ] State clearly in the privacy policy: text submitted for AI review, title generation, or caption generation is sent to the Kwils backend and processed by DeepSeek to generate the requested result.
- [ ] State clearly that the first text-AI phase does not upload video.
- [ ] Revisit whether AI text is linked to a user identity after the account system is added. The current controlled beta is anonymous.
- [ ] Add privacy-policy and support URLs before App Store submission.

## 6. HTTPS And ATS

- [ ] Replace `https://api.kwils.example` in `Kwils/Support/Info-Release.plist` with the real Kwils HTTPS backend URL.
- [ ] Verify the production TLS certificate and certificate chain.
- [ ] Confirm `Info-Release.plist` has no `NSAppTransportSecurity` exception.
- [ ] Keep local-network HTTP support in `Info-Debug.plist` only.
- [ ] Confirm the iOS app calls the Kwils backend only. It must never call `api.deepseek.com` directly.

## 7. DeepSeek Key Boundary

- [ ] Revoke the key that was exposed during initial setup and generate a new server-only key.
- [ ] Put the rotated key in `server/.env` or the approved server secret manager only.
- [ ] Confirm `.env` is not committed.
- [ ] Search the archive and source tree for `sk-`, `DEEPSEEK_API_KEY`, and `api.deepseek.com`.
- [ ] Confirm the iOS archive contains no DeepSeek key, no DeepSeek endpoint, and no provider credentials.

## 8. AI Feature Behavior

- [ ] Test AI training review with valid, empty, long, and sensitive-looking inputs.
- [ ] Test AI video-title generation and confirm the generated title remains editable.
- [ ] Test AI community-caption generation and confirm the generated caption remains editable.
- [ ] Confirm AI output is never automatically published.
- [ ] Confirm loading, empty, timeout, server-unavailable, rate-limit, invalid-response, and retry states are understandable.
- [ ] Keep video highlight analysis labeled as Beta demo until the real video pipeline is connected.

## 9. User-Generated Content

- [ ] Decide whether remote community publishing is enabled. It is local demo behavior in the current repository.
- [ ] Before remote publishing launches, implement reporting, blocking, moderation, content removal, and support contact flows.
- [ ] Review generated captions before publishing. AI text must remain user-editable and user-confirmed.

## 10. Account And Abuse Protection

- [ ] For controlled anonymous TestFlight testing, keep backend access restricted and monitor usage.
- [ ] Before public App Store rollout, connect Kwils user-token validation in the backend.
- [ ] Apply per-user quota after login is implemented. Keep the basic per-IP rate limit as a second layer.
- [ ] Do not embed a shared backend secret in the iOS app as a substitute for user authentication.

## 11. TestFlight Flow

- [ ] Run `npm run typecheck && npm test && npm run build` in `server`.
- [ ] Run `xcodegen generate` in `ios/KwilsApp`.
- [ ] Build and test the iOS app on simulator.
- [ ] Point a Debug build at the local gateway and test all three AI paths.
- [ ] Point a release-candidate build at the real HTTPS gateway and repeat the AI checks.
- [ ] Archive, validate, and upload to App Store Connect.
- [ ] Use internal TestFlight testers first, then external testers after privacy copy and support contacts are ready.

## 12. Crash And Runtime Review

- [ ] Review Xcode runtime logs for crashes, main-thread stalls, and privacy leaks.
- [ ] Confirm prompts, generated text, user tokens, and provider secrets are not printed.
- [ ] Review TestFlight crash reports and organizer diagnostics before increasing tester count.
- [ ] Test with airplane mode, slow network, provider timeout, and backend restart.

## 13. App Store Review Notes

- [ ] Explain that Kwils text AI sends user-entered text to the Kwils backend for DeepSeek-assisted generation.
- [ ] Explain that users can edit generated content and must confirm any save or publish action.
- [ ] Explain which features are controlled beta, local demo, or future integration.
- [ ] Provide a review account once remote login exists.
- [ ] Do not claim cloud sync, membership payment, hardware control, or production video AI until those systems are connected and verified.

## Live Relay In-App QA Script (Capture → Cloud Relay)

App-internal live-relay states are explicit and honest (`LiveRelayState`: unauthenticated / backendUnavailable / relayUnavailable / requestFailed / configured / ready). Run this before any live claim:

1. **Not logged in** — open 录制 → 直播中心 → Kwils 云中继, tap `获取中继地址并填入`.
   - Expected: the login sheet appears and the message reads **“请先登录后获取 Kwils 云中继地址”**. It must NOT say “服务器待上线 / 云中继暂不可用”.
2. **Logged in, backend not configured / unreachable** — log in against a non-working/placeholder backend, tap the same button.
   - Expected: **“云中继服务暂不可用,请稍后重试或先用其他方式直播”** (backendUnavailable), or **“云中继获取失败:<reason>”** when the server returns a concrete reason (requestFailed). Never a fake success.
   - If the server explicitly reports relay not ready: **“云中继尚未就绪,请稍后重试或先用其他方式直播”** (relayUnavailable).
3. **Real production config (PUBLIC_RTMP_HOST + SRS deployed), logged in** — full chain:
   - 登录 → tap `获取中继地址并填入` → expect **“✅ 中继地址已填入「自定义 RTMP」…”** (server/streamKey filled into 自定义 RTMP).
   - 开始推流(App 直推中继)→ SRS `on_publish` 用本人 streamKey 鉴权通过 → 服务端按已启用平台 `forward` 转推。
   - 直播结束 → SRS DVR `on_dvr` 回调把整场录像落入本人云空间(videos)。
   - 管理后台 `/admin/media/recordings` / `/admin/media/dashboard` 可见该录像证据;`/storage/usage` 配额更新;App 云空间/回放可见。
   - Server contract: `/live/ingest` returns only `{server, streamKey, url, note}` (the user's own stream credential), no server secret; unauthenticated → 401 (auth distinguishable). Covered by `server/tests/live.routes.test.ts`.

Note: automated tests (iOS state mapping + server ingest contract) passing does NOT mean a real logged-in iPhone live chain is verified. Real device + SRS/RTMP/storage walkthrough is still required (P0).

## Current Manual Blockers

- The production HTTPS backend URL is not yet available. Release uses `https://api.kwils.example` as an intentionally non-working placeholder.
- Backend deployment is not performed by this repository change.
- DeepSeek live requests are not run without a rotated server-only key and explicit approval for paid API usage.
- Public App Store rollout still needs real Kwils user-token validation and remote community moderation decisions.
