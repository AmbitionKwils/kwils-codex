# Admin Release Check

Date: 2026-06-20

## Done
- Admin typecheck passes.
- Admin build passes.
- Navigation covers recordings, highlights, Arena posts, matches, reports, AI jobs, datasets, training jobs, models, venues, devices, membership, storage, system settings, and release checks.
- Resource tables preserve search, filters, pagination, status tags, detail drawer, loading, empty, confirmation, success, and failure states.
- Generic backend resource contract now covers every RC Admin slug and persists actions in SQLite.
- Admin media dashboard, recordings, exports, AI jobs, failed jobs, and audit routes can read live backend state when `KWILS_API_BASE_URL` is configured.

## Mock
- Seed rows remain fallback data when live backend rows are empty or unavailable.

## Beta
- Membership/storage/release settings are operator visibility beta.
- Cloud AI and multi-angle administration is staged.

## Real API-ready
- `/api/admin/resource/[slug]` can proxy to backend resources when configured.
- Express `/admin/resources/:slug` returns backend-readable rows for recordings, highlights, Arena posts, matches, reports, AI jobs, datasets, training, models, venues, devices, membership, storage, system settings, and release checks.

## Blocked
- Production admin accounts and live operator data approval.
- Browser role walkthrough was not performed in this automated pass.

## P0
- Manual login/role walkthrough with dev accounts before release demo.

## P1
- ~~Address existing Turbopack NFT warning from the old provider test route.~~ Resolved: old assistant shell removed entirely; admin build no longer emits the NFT trace warning.
- Replace fallback rows with production operator data after backend deployment.

## P2
- Add automated Admin UI smoke tests.

## Next Version
- Fine-grained RBAC audit exports and moderation appeal workflow.
