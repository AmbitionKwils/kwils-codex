# Kwils Field QA (Real Device)

Updated: 2026-07-03

## Purpose

The biggest remaining release blocker is that "real iPhone Capture → upload/live/SRS/DVR/storage/admin"
has never been exercised end to end and captured as auditable evidence. This doc describes
`ios/KwilsApp/scripts/device-field-qa.sh` (`npm run ios:field-qa`), a local, repeatable runner that
makes that chain executable and auditable — without deploying backend, without paid/cloud services,
and without ever fabricating a PASS. If a real iPhone is not connected or not ready, the script exits
non-zero with an honest `BLOCKED` reason and the exact next human action. It does not move the release
gate by itself; see [KWILS_RELEASE_GATE.md](KWILS_RELEASE_GATE.md).

## What it automates

1. **Device detection** — `xcrun devicectl list devices --json-output`, filtered to a physical iPhone
   (`reality=physical`, `deviceType=iPhone`). If devicectl produces no output, it falls back to
   `xcrun xctrace list devices` (plain-text device list only — no readiness fields, so that path always
   ends in `BLOCKED` and skips build/install/launch). Hard gates: `pairingState=paired` and
   `developerModeStatus=enabled`. `ddiServicesAvailable=false` is a warning only (install can still
   succeed). The raw devicectl JSON is parsed from a temporary file that is deleted on exit; the
   persisted `01-device-detection.json` is redacted.
2. **Environment summary (no secrets)** — Xcode/macOS version, `CODE_SIGN_STYLE` +
   `DEVELOPMENT_TEAM` read from the existing `project.pbxproj` (Team ID is a public developer-account
   identifier, not a secret; the script never invents or edits signing config), and an optional
   `FIELD_QA_API_BASE_URL` env var classified as offline/local/LAN/production-looking (value itself is
   not a secret, just a network address; still passed through the same redaction filter as a
   defense-in-depth measure).
3. **Build + install + launch on device** — only attempted when step 1 finds a ready device:
   `xcodebuild build -configuration Debug -destination platform=iOS,id=<udid> -allowProvisioningUpdates`
   (uses the already-authenticated Xcode account tied to the existing Automatic signing config — no new
   credentials), then `xcrun devicectl device install app` and
   `xcrun devicectl device process launch --terminate-existing`. Every failure records the real
   devicectl/xcodebuild error text (redacted) — including a specific, actionable message for the common
   first-install "developer certificate not trusted" error — never a guessed or generic success.
4. **Redacted evidence capture** — every command's stdout/stderr and every persisted devicectl JSON
   artifact are piped through a `sed -E` redactor (`Bearer <token>`, `sk-<key>`, `user:pass@host`,
   physical-device UDID patterns) before they are written to disk, even though these commands should
   not normally emit secrets. The environment summary also avoids printing full backend-internal-token
   env-var names.

## What remains manual (script cannot do these)

The script cannot drive the app's UI (no XCUITest target exists; see
[KWILS_CHANGELOG.md](KWILS_CHANGELOG.md) 2026-07-01 for why extending the shell smoke was chosen over
adding one). It prints a checklist of evidence files a human must produce with the real device, and
checks only for their presence — never their correctness:

As of 2026-07-03, the App's Media Workbench -> `现场 QA` screen mirrors this same 7-item evidence
contract. It shows the script-aligned item ids and required file paths, separates app-detectable
diagnostic signals from screenshot evidence, and copies a redacted `Field QA Evidence Guide` intended
for `evidence/field-release-qa-summary.txt`. The App still cannot mark screenshot items as complete;
the six screenshot files remain `BLOCKED` until a human captures and places them in the evidence
folder, then the shell runner can upgrade them only to `MANUAL`.

| # | Manual step | Evidence file |
|---|---|---|
| 1 | Camera permission granted (tap "Allow" on the App's prompt) | `evidence/screenshots/01-camera-permission.png` |
| 2 | Real capture started | `evidence/screenshots/02-capture-start.png` |
| 3 | Capture stopped and saved (local asset created) | `evidence/screenshots/03-capture-stop.png` |
| 4 | Logged in and fetched a live-relay ingest address | `evidence/screenshots/04-live-relay-ingest.png` |
| 5 | Recording/live asset visible as uploaded in-app | `evidence/screenshots/05-upload-visible.png` |
| 6 | Asset visible in `/admin/media/dashboard` or `/admin/media/recordings` | `evidence/screenshots/06-admin-visible.png` |
| 7 | In-app "现场 QA" copy summary (Media Workbench → 现场 QA → copy) | `evidence/field-release-qa-summary.txt` |

Each item is reported as:
- **BLOCKED** — file absent, no evidence yet.
- **MANUAL** — file present, but the script never asserts PASS; a human must still confirm the
  screenshot/text actually shows the claimed state.

This is intentional: the task requirement is "never claim PASS for manual steps unless explicit
evidence files are present; otherwise mark them BLOCKED/MANUAL" — non-empty evidence presence upgrades
a step from BLOCKED to MANUAL, never to an automated PASS.

## How to run

```bash
npm run ios:field-qa
# or directly:
bash ios/KwilsApp/scripts/device-field-qa.sh
# to target a specific paired device by UDID:
bash ios/KwilsApp/scripts/device-field-qa.sh --device <udid>
# to refresh the same evidence folder after adding manual screenshots/text:
bash ios/KwilsApp/scripts/device-field-qa.sh --resume runs/field-qa/<timestamp>
```

Optional: `FIELD_QA_API_BASE_URL=http://<mac-lan-ip>:<port> npm run ios:field-qa` to point the launched
app at a local Node instance (never a placeholder for real credentials — just a network address).

Each run creates a fresh, timestamped folder (git-ignored) and prints its path on exit:

```
runs/field-qa/<YYYYMMDDTHHMMSS>/
  01-device-detection.json       (redacted persisted copy)
  01-xctrace-fallback.log       (only when the devicectl fallback path is used)
  02-environment.md
  03-build.log
  04-install.json / 04-install.log (redacted persisted copies)
  05-launch.json / 05-launch.log   (redacted persisted copies)
  evidence/
    screenshots/01-camera-permission.png ... 06-admin-visible.png
    field-release-qa-summary.txt
  SUMMARY.md
```

Exit code is `0` only when every automated stage passes (build/install/launch); it is still `1`
(BLOCKED) if any manual checklist item lacks evidence — automated PASS never implies the run is
release-ready. Exit code is `1` whenever any stage is BLOCKED.

When you add manual screenshots or the in-app `现场 QA` text, use the `--resume` command printed at
the bottom of `SUMMARY.md`. That keeps the same `runs/field-qa/<timestamp>` folder and refreshes the
summary without losing the evidence to a new timestamp. For safety, `--resume` only accepts paths under
`runs/field-qa/`.

## Feeding results into the release-evidence gate

`SUMMARY.md` is written to be pasted directly into the `/admin/media/dashboard` release-evidence panel
(`archiveReleaseEvidence`, see [KWILS_RELEASE_GATE.md](KWILS_RELEASE_GATE.md)), with
`environment: device-field-qa`. Archiving is not approval — it still requires a reviewer to mark it
`accepted` before it counts toward the `release-evidence-accepted` gate. The release gate stays
**NOT READY** until an accepted archive exists that reflects a real run with all 7 manual checklist
items genuinely confirmed, not just present.

## Known environment limitation observed during development

In this environment the one paired test device (iPhone Air, iOS 27.0 Beta) has a flaky Wi-Fi debug
tunnel (`tunnelState` fluctuates, `ddiServicesAvailable=false`), which produced real, varying
BLOCKED outcomes across repeated runs (untrusted-certificate on first install, then transient
"device disconnected" / "failed to install" errors). This is a genuine property of the test hardware,
not a script defect — the script's job is to surface it honestly, which it does. A USB connection or a
non-Beta iOS device is expected to be materially more stable.
