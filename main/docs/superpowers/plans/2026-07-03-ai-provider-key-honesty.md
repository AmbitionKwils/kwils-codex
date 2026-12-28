# AI Provider Key Honesty Hardening

## Goal

Make `/admin/settings/ai-providers` honest in mock mode: built-in cloud providers must not look configured until an admin enters an API key.

## Assumptions

- Do not connect real KMS/DB/secrets in this pass.
- Keep the neutral provider settings surface; do not restore any old assistant/Mavis UI.
- Preserve the existing in-memory mock architecture so admin build remains stable.

## Plan

1. Remove seeded demo keys from built-in cloud providers.
   - Verification: source test forbids `DEMO_*` seed keys and asserts cloud provider `apiKey: ""`.
2. Adjust provider page copy so it states mock storage and production KMS/DB boundary.
   - Verification: source test requires "未配置 Key" and "生产需接数据库/KMS".
3. Update release docs/report with the exact real/mock boundary.
   - Verification: docs mention fake seeded keys are removed but durable provider storage is still open.
4. Run focused and admin verification.
   - Verification: focused source test, admin tests/typecheck/build, protected opening/gate checks.
