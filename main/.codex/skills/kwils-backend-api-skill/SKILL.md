---
name: kwils-backend-api-skill
description: Use for Kwils backend/API work, including user login, auth, video upload, cloud space, membership permissions, AI task APIs, logs, security, database design, and integration contracts.
---

# Kwils Backend API Skill

## Responsibilities

Design and implement backend capabilities for Kwils when explicitly requested.

Core domains:

- User login and session/auth state.
- Video upload and metadata.
- Cloud video library.
- Membership permissions and quotas.
- AI task creation, progress, result, and retry.
- Logs, audit trails, and error handling.
- Secure API contracts for mini program and website.

## Safety Rules

- Never hardcode secrets.
- Never connect production databases or paid cloud services without approval.
- Never run destructive database operations without explicit confirmation.
- Use environment variables and documented placeholders.
- Validate file size, file type, auth, ownership, and quotas for uploads.
- Avoid leaking stack traces or private paths to clients.

## Checklist

- API contract is documented.
- Auth and ownership checks are clear.
- Input validation exists.
- Upload limits and allowed file types are defined.
- AI task state model is explicit: queued, processing, succeeded, failed, canceled.
- Membership/permission behavior is enforced server-side, not only in UI.
- Logs include useful request/task context without secrets.
- Errors are stable and client-readable.
- Tests or manual verification cover success and failure paths.

## Output Standard

Backend delivery should include:

- Changed endpoints/files.
- API contract summary.
- Auth/security assumptions.
- Env vars required.
- Migration/database notes if any.
- How to run locally.
- What remains mock or disconnected.

## Never Do

- Do not deploy backend changes to production without approval.
- Do not store API keys in source control.
- Do not upload real user videos to third-party AI/storage services without approval.

