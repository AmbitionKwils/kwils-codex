---
name: kwils-miniapp-qa-skill
description: Use for Kwils WeChat mini program pre-release QA, checking dead buttons, fake functions, page errors, recording/import flows, login state, permissions, cloud/AI/member claims, and WeChat audit risks.
---

# Kwils Miniapp QA Skill

## Responsibilities

Perform release-readiness review for the Kwils WeChat mini program.

Focus on:

- User-facing breakage.
- Misleading product states.
- WeChat audit risk.
- Dead navigation.
- Runtime errors.
- Permission and login edge cases.

## QA Checklist

- All visible buttons either work, navigate, or clearly show beta/not connected.
- Recording entry handles permission denied, permission granted, active recording, save, and cancel states.
- Import flow handles no file, invalid file, large file, upload unavailable, and success states.
- Video library handles empty, loading, filtered, and detail states.
- AI feature shows beta/task status if real AI is not connected.
- Cloud space does not imply real storage unless backend is live.
- Membership does not imply payment is live unless payment is connected.
- Discovery/community avoids illegal, medical, gambling, adult, or copyrighted media risk.
- Login state and user profile state are explicit.
- No console/runtime errors in tested flows.
- No obvious layout overflow on common phone widths.

## Output Standard

QA output should lead with findings:

- P0: blocks release or causes broken core flow.
- P1: important release risk.
- P2: polish or future improvement.

Then include:

- Tested scope.
- Untested scope.
- Commands/tools used.
- Release recommendation: pass, pass with notes, or block.

## Never Do

- Do not silently fix unrelated product behavior during QA unless explicitly asked.
- Do not approve a fake feature as release-ready.
- Do not connect real cloud/payment/backend services during QA without approval.

