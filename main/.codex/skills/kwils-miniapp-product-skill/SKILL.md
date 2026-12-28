---
name: kwils-miniapp-product-skill
description: Use for Kwils WeChat mini program product design and implementation, including home, recording, video library, discovery, profile, AI, cloud space, membership, young sports UI, and native workflow polish.
---

# Kwils Miniapp Product Skill

## Responsibilities

Turn the Kwils WeChat mini program into a usable sports video product, not a collection of static pages.

Own productization for:

- Home/dashboard.
- Recording entry.
- Video import.
- Video library.
- AI highlight workflow.
- Cloud space.
- Discovery/community.
- Profile/account.
- Membership.
- Device control when hardware is ready.

## Product Rules

- The mini program is where actual product use happens.
- Keep page states clear: empty, loading, success, failed, permission required, logged out, beta unavailable.
- Buttons must either perform a real local action, navigate somewhere, or clearly say the feature is beta/not connected.
- Avoid website-style hero sections inside the mini program.
- Prioritize speed, one-hand use, scan-friendly cards, and sports energy.

## Checklist

- Tab/page navigation works.
- Primary recording/import flow is discoverable.
- Video library has realistic states and filters.
- AI workflow has task status, not fake instant magic.
- Cloud space distinguishes local mock data from real backend.
- Membership is not represented as paid/live unless payment is connected.
- Community/discovery content feels like sports posts, not menu tiles.
- Login and permission states are handled.
- WeChat audit-sensitive content is avoided.
- No dead buttons or misleading live-service claims.

## Output Standard

For miniapp changes, output:

- Pages changed.
- User flows improved.
- What is real, mock, beta, or future.
- QA checks run.
- Any WeChat platform risks.

## Never Do

- Do not imply recording/upload/AI/payment is production-ready if backend is absent.
- Do not add cloud, payment, SMS, or AI provider calls without approval.
- Do not expose user identifiers, secrets, or private video data.

