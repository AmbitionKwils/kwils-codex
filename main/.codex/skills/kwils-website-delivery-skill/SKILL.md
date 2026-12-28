---
name: kwils-website-delivery-skill
description: Use for Kwils Next.js official website delivery, Apple-style landing/product page work, responsive layout, Framer Motion, CTA/forms, README, deployment readiness, and website QA.
---

# Kwils Website Delivery Skill

## Responsibilities

Deliver the Kwils official website as a production-grade brand and product narrative site.

The website must explain:

- What Kwils is.
- Why badminton recording matters.
- How AI highlight generation fits the experience.
- What the mini program does.
- What hardware/community/cooperation vision exists.
- How users join beta or start cooperation.

## Required Stack

- Next.js App Router.
- React.
- TypeScript.
- Tailwind CSS.
- Framer Motion.
- lucide-react.

## Website Sections To Preserve Or Improve

- Navbar.
- Hero.
- Product statement.
- Pain points.
- Core capabilities.
- Mini program showcase.
- AI workflow.
- Hardware vision.
- Community.
- Audience.
- Partnership.
- Beta form.
- FAQ.
- Footer.

## Checklist

- First screen looks like a mature product website, not a generic landing page.
- Website is not a web clone of the mini program.
- Every CTA has a clear destination and hover/active state.
- Beta/cooperation form validates fields and gives local success feedback if no backend exists.
- AI, hardware, cloud, and membership claims are marked beta/future when needed.
- Desktop, tablet, and mobile layouts have no horizontal overflow.
- Motion is lightweight and respects reduced-motion expectations.
- No unused imports, broken references, missing assets, console errors, or hardcoded secrets.
- README explains setup, structure, asset replacement, form replacement, deployment, placeholders, and backend needs.
- Deployment packages must not overwrite protected opening animation assets unless explicitly approved.
- After successful verification, normal Kwils website updates must be uploaded to the current Alibaba Cloud server by default, per the user's standing instruction.
- Opening animation has highest protection: run `npm run verify:opening` before build/deploy and do not modify `components/IntroAnimation.tsx`, the protected opening CSS block, or opening assets unless the user explicitly says to modify the opening animation.

## Verification

Prefer:

- `npm run typecheck`
- `npm run verify:opening`
- `npm run build`
- Browser/Playwright screenshot checks for desktop and mobile
- Form validation check
- Console/request error check

## Output Standard

Final delivery should include:

- Pages and sections completed.
- Components changed.
- Design system summary.
- Responsive and motion notes.
- Form behavior.
- Placeholder content.
- What needs backend or real assets later.
- Commands run and results.
- Deployment status if deployment was explicitly requested.

## Never Do

- Do not skip Alibaba Cloud upload after normal website updates unless the user explicitly asks for local-only work.
- Do not write fake server submission logic.
- Do not overwrite server opening animation assets without explicit approval.
- Do not modify opening animation code, styles, text layer, timing, video source, skip behavior, or assets from a generic website/UI request.
- Do not treat the standing website deployment approval as permission for backend production changes, paid APIs, payment, databases, real cloud services, or secret/key configuration.
