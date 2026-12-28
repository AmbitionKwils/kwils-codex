# UI/UX Final Review

Date: 2026-06-20

## Done
- iOS Capture already exposes denied permissions, simulator/camera readiness, recording, paused, finish confirmation, saving/generation overlay, and review surfaces.
- Replay detail now shows visible AI progress, failed job retry, cancellation, empty timelines, template selection, save draft, export/share, and Beta labels.
- Admin resource pages retain search, filters, pagination, status tags, detail drawer, loading, empty state, confirmation, and success/failure feedback.
- App build, install, launch, and unit test suite pass on a physical iPhone.

## Mock
- Admin rows are representational until backend data is connected.
- Some Replay AI result previews depend on local/mock AI provider output.

## Beta
- Cloud/multi-angle UI is labeled Beta.
- Player detail is labeled Beta.

## Real API-ready
- Admin and iOS surfaces expose the right state shapes to connect real backend responses.

## Blocked
- Human-operated real camera/mic UX pass is still required on the physical iPhone.
- Real upload speed/failure UI needs production storage activation.

## P0
- Human-operated real-device smoke for camera/mic denied/granted flows.
- Verify no text overflow on small iPhone during the manual capture pass.

## P1
- Manual Admin role walkthrough for every new module.
- Confirm upload/AI failure states with backend unavailable and available.

## P2
- Figma polish pass for dense Admin views.

## Next Version
- Richer player analytics once real model outputs exist.
