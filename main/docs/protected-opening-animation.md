# Kwils Protected Opening Animation

The opening animation is locked at the highest project protection level.

No one should modify it unless the user explicitly says:

```text
修改开场动画
```

Generic website requests do not count. Examples that do not authorize changes:

- 改官网
- 优化首页
- UI 调整
- 上传服务器
- 最终交付
- 改 Hero
- 完善动效

## Protected Scope

Protected source:

- `components/IntroAnimation.tsx`
- The protected opening animation block in `app/globals.css`

Protected local assets:

- `public/assets/kwils-opening.mp4`
- `public/assets/kwils-signature.mp4`
- `public/assets/kwils-signature-poster.png`
- `assets/kwils-signature.mp4`
- `assets/kwils-signature-poster.png`

Protected server assets:

- `/var/www/kwils/assets/kwils-opening.mp4`
- `/var/www/kwils/assets/kwils-opening-enhanced.mp4`
- `/var/www/kwils/assets/kwils-signature.mp4`
- `/var/www/kwils/assets/kwils-signature-poster.png`

## Guard Script

Run:

```bash
npm run verify:opening
```

`npm run build` also runs this guard automatically through `prebuild`.

If the guard fails, stop. Do not deploy.

## Approved Change Procedure

Only after the user explicitly says to modify the opening animation:

1. Set `KWILS_ALLOW_OPENING_ANIMATION_CHANGE=1` for the intentional change task.
2. Make the smallest possible change.
3. Update the expected hashes in `scripts/verify-opening-protection.mjs`.
4. Run `npm run verify:opening`.
5. Run `npm run typecheck`.
6. Run `npm run build`.
7. Deploy with protected server assets excluded unless the user explicitly approved replacing those assets.
8. Verify server opening asset hashes after deploy.
9. Document exactly what changed.

## Server Deployment Rule

Deployment packages must exclude:

```text
assets/kwils-opening.mp4
assets/kwils-opening-enhanced.mp4
assets/kwils-signature.mp4
assets/kwils-signature-poster.png
```

The current opening video must continue to resolve as:

```text
/assets/kwils-opening.mp4
```

