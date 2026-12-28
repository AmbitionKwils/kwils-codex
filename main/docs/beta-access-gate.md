# Kwils Private Beta Access Gate

The official website uses an owner-protected private beta access gate.

## Required Behavior

- The existing protected opening animation plays first.
- After the opening animation leaves, visitors see the private beta gate.
- The public root page does not contain the full website preview.
- Authorized visitors enter the full website at `/preview`.
- Unauthorized `/preview`, share-page, and `/api/` requests are rejected by the server.
- No public registration entry is exposed by the gate.

## Security Model

- The browser never receives the beta password.
- The production server stores only a salted `scrypt` password hash.
- Successful login creates a signed `HttpOnly`, `Secure`, `SameSite=Strict` cookie.
- Access expires after 12 hours.
- Login attempts use server-side rate limiting.
- Production configuration lives in `/etc/kwils/beta-access.env` with mode `600`.

No public website can be made mathematically impossible to attack. This gate is designed as a real server-side control, not a removable frontend overlay.

## Protection Rule

Do not remove, bypass, weaken, or replace the beta gate unless the owner explicitly authorizes changing or removing it.

Before build:

```bash
npm run verify:gate
```

After deployment:

```bash
node /usr/local/lib/kwils/verify-live-beta-access-gate.mjs
```

For an explicitly approved gate change, use:

```bash
KWILS_ALLOW_BETA_ACCESS_CHANGE=1
```
