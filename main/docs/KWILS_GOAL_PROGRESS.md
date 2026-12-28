# Kwils Goal Progress

Updated: 2026-07-02

## Overall Readiness

This file tracks progress toward the long-term product goal: a commercial-grade sports-tech platform covering iOS capture, AI media processing, replay/highlights, community, venue/device operations, membership, cloud storage, admin operations, model training, and release evidence.

The percentages below are not marketing claims. They are release-owner estimates based on current checked-in docs, local verification, and known blockers. Production, device, storage, and paid-service paths count only when verified against the real environment.

Admin visibility:

- `/admin/dashboard` shows the top-level progress card and the first three required actions.
- `/admin/release-check` shows the full progress breakdown, release blockers, evidence gate, Field QA status, production smoke readiness, and release cockpit.

| Milestone | Current estimate | Meaning |
| --- | ---: | --- |
| Internal Beta | 75% | Engineering loop is mostly operable locally; release evidence path exists; real iPhone and production evidence still block release. |
| External Beta | 55% | Core media/admin loop is credible, but production env, live relay, weak-network upload, storage, and source-control baseline still need proof. |
| Commercial Release | 35% | Needs production hardening, payments/membership maturity, real AI/model services, monitoring, support operations, privacy/security polish, and growth systems. |

## Progress By Pillar

| Pillar | Estimate | Current state | Main blocker |
| --- | ---: | --- | --- |
| iOS app core experience | 68% | Today/replay/capture/media workbench/local smoke are substantially verified; simulator tests pass; honest local/offline states exist. | Real iPhone capture/upload/live-relay evidence and weak-network upload proof. |
| Admin operations system | 78% | Media console, release check, evidence archive/review, AI jobs, recordings, provider/config surfaces, browser smokes, and honest fallback are in place. | Production env configuration and production browser smoke with real QA credentials. |
| AI/media processing loop | 52% | AI job state, retry/cancel, local/fallback flows, model/provider surfaces, dataset/training admin surfaces exist. | Real model services, training workers, actual inference outputs, and production storage linkage. |
| Release/DevOps readiness | 58% | Release gate, runtime readiness, Field QA runner, browser smokes, CI checks, and source-control boundary work exist. | Production URL, QA credentials, real SSE/proxy/storage checks, first baseline commit/remote decision. |
| Commercialization/growth | 28% | Membership/cloud/storage/business surfaces are present as product areas. | Real payment flow, entitlements, pricing, renewal, billing reconciliation, and growth analytics. |
| Data/model training system | 30% | Admin concepts and task surfaces exist; PC/GPU training direction is defined at a planning level. | Real training job runner, dataset ingestion, labeling workflow, artifact registry, deployment path to app/server. |

## Release Gate Status

Current status: **NOT READY**.

The gate is blocked by evidence, not by a missing checklist UI:

1. Real iPhone Field QA needs all 7 manual evidence items completed and archived.
2. Production/preproduction admin URL and authorized QA credentials are needed for `browser-smoke:production-env`.
3. Production SSE behavior must be checked through the deployed reverse proxy.
4. Object storage and quota behavior must be verified with real configuration.
5. Logged-in live relay must prove `/live/ingest -> RTMP/SRS -> DVR/storage -> admin/app visibility`.
6. Source-control baseline and remote repository decisions are still pending user approval.

## Estimated Timeline

These estimates assume focused work and no major infrastructure surprises:

| Target | Estimate | Required inputs |
| --- | --- | --- |
| Internal Beta candidate | 2-4 days | User provides device access/time for Field QA; deployed admin URL and QA credentials are available; no major production proxy/storage issue. |
| External Beta candidate | 1-2 weeks | Production env, weak-network upload, live relay, storage, evidence approval, source-control baseline, and deployment smoke are completed. |
| Commercial launch candidate | 6-10 weeks | Adds payments, entitlement enforcement, real model/training services, monitoring/alerts, privacy/security pass, support ops, and product polish. |

## Next Highest-Leverage Work

1. Finish Claude's current release cockpit task and verify its report before layering new release UI.
2. Run real iPhone Field QA with `npm run ios:field-qa -- --open-summary`, fill the evidence folder, resume, archive, and get reviewer `accepted`.
3. Run production admin smoke with runtime-only environment variables, never committing credentials.
4. Validate live relay on a logged-in real device through the deployed RTMP/SRS/storage chain.
5. Decide source-control baseline: what enters the first private repo commit, what stays ignored, and when to push.

The admin UI surfaces these as operational next actions:

| Priority | Action | Owner | Required evidence | Admin entry / command |
| --- | --- | --- | --- | --- |
| P0 | Run real-device Field QA, complete all 7 evidence items, and approve as `accepted`. | Release / iOS | `device-field-qa` archive + reviewer `accepted` | `/admin/media/dashboard`; `npm run ios:field-qa -- --open-summary` |
| P1 | Run browser smoke against the production/preproduction admin URL with QA credentials. | Release / Admin | `production-env` browser smoke pass log | `/admin/media/config`; `ADMIN_BROWSER_SMOKE_BASE_URL=https://... ADMIN_BROWSER_SMOKE_EMAIL=... ADMIN_BROWSER_SMOKE_PASSWORD=... npm run browser-smoke:production-env` |
| P2 | Verify production SSE, object storage, live relay, and weak-network upload recovery. | Backend / iOS | SSE/OSS/RTMP/DVR/storage/admin/app chain evidence | `/admin/media/config`; deployed env + logged-in device QA |
| P3 | Confirm source-control baseline: first private repo commit scope and ignore list. | Release Owner | `FIRST_BASELINE_COMMIT_MANIFEST` + private repo decision | `/admin/release-check`; manual approval required before commit/push |
| P4 | Connect the real training runner, model registry, and deployment feedback path. | AI / Backend | training job runner + model artifact registry + app/server deployment path | `/admin/training`; blocked until runner endpoint and registry are configured |

## Definition Of Done For Each Milestone

Internal Beta is done when:

- Local automated gates stay green.
- Real iPhone Field QA evidence is complete and accepted.
- Admin production smoke passes against a real URL.
- Release gate shows no P0 blockers.
- Known fallback/mock surfaces are explicitly labeled.

External Beta is done when:

- Internal Beta criteria are met.
- Production SSE/storage/live relay are verified.
- Weak-network upload recovery is manually proven.
- Source-control baseline is committed and reproducible.
- User-facing error states are honest and non-demo.

Commercial Release is done when:

- External Beta criteria are met.
- Membership/payment/entitlement systems are real and tested.
- AI inference/training/deployment path is real or explicitly scoped out.
- Monitoring, logs, backup, security, privacy, and support workflows exist.
- Product quality is consistent across app, admin, backend, and docs.
