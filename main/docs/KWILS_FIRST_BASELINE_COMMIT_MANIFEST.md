# Kwils First Baseline Commit Manifest

Updated: 2026-07-02

This manifest is a no-side-effect plan for creating the first clean private-repository baseline. It is not a commit record. No commit, push, deployment, remote creation, or destructive git command has been performed.

## Baseline Problem

The current worktree is effectively untracked. `git status --short` lists the whole Kwils project as `??`, which makes release review, rollback, collaboration, and deployment packaging unsafe.

The goal of the first baseline is to commit source, docs, and deliberate project context while excluding generated artifacts, local state, raw evidence, credentials, and ambiguous media assets that need a product decision.

## Group 1 · Source-Control Hygiene And Release Docs

**Risk:** Low  
**Commit message:** `chore: establish source-control hygiene baseline`

### Include

- `.gitignore`
- `.vercelignore`
- `AGENTS.md`
- `README.md`
- `docs/`
- `.claude/reports/2026-07-02-source-control-release-baseline-report.md`
- `.claude/reports/2026-07-02-post-baseline-commit-manifest-report.md`
- `docs/KWILS_SOURCE_CONTROL_BASELINE.md`
- `docs/KWILS_FIRST_BASELINE_COMMIT_MANIFEST.md`

### Why

These files define project rules, release state, source-control boundaries, and the audit trail required for future Claude/Codex handoffs.

### Do Not Include In This Group

- raw generated QA output
- raw device evidence
- local env files
- local build products

## Group 2 · Admin / Server / iOS Product Source

**Risk:** Medium  
**Commit message:** `feat: baseline Kwils app admin server release loop`

### Include

- `apps/admin/.env.example`
- `apps/admin/.gitignore`
- `apps/admin/README.md`
- `apps/admin/app/`
- `apps/admin/lib/`
- `apps/admin/scripts/`
- `apps/admin/next.config.js`
- `apps/admin/package-lock.json`
- `apps/admin/package.json`
- `apps/admin/postcss.config.js`
- `apps/admin/proxy.ts`
- `apps/admin/tailwind.config.ts`
- `apps/admin/tsconfig.json`
- `apps/admin/vercel.json`
- `server/.env.example`
- `server/API.md`
- `server/README.md`
- `server/db/`
- `server/deploy/`
- `server/docs/`
- `server/package-lock.json`
- `server/package.json`
- `server/schema.sql`
- `server/src/`
- `server/tests/`
- `server/tsconfig.json`
- `ios/KwilsApp/BrandAssets/`
- `ios/KwilsApp/Kwils/`
- `ios/KwilsApp/Kwils.xcodeproj/project.pbxproj`
- `ios/KwilsApp/Kwils.xcodeproj/project.xcworkspace/contents.xcworkspacedata`
- `ios/KwilsApp/Kwils.xcodeproj/xcshareddata/`
- `ios/KwilsApp/KwilsTests/`
- `ios/KwilsApp/README.md`
- `ios/KwilsApp/ShuttleModel.md`
- `ios/KwilsApp/docs/`
- `ios/KwilsApp/project.yml`
- `ios/KwilsApp/scripts/`

### Why

These are the active product surfaces and release loop: admin SaaS, Node API, iOS App, tests, scripts, and deploy templates. Example env files are safe templates; real env files are excluded.

### Do Not Include In This Group

- `apps/admin/.next/`
- `apps/admin/node_modules/`
- `apps/admin/tsconfig.tsbuildinfo`
- `server/.env`
- `server/data/`
- `server/dist/`
- `server/node_modules/`
- `ios/KwilsApp/Kwils.xcodeproj/xcuserdata/`
- `ios/KwilsApp/Kwils.xcodeproj/project.xcworkspace/xcuserdata/`
- real provisioning profiles, certificates, or raw device JSON

## Group 3 · Project Agent / Task / Report Context

**Risk:** Medium  
**Commit message:** `docs: preserve release-owner agent context`

### Include

- `.codex/skills/`
- `.codex/subagents/`
- `.codex/mcp.example.toml`
- `.claude/tasks/`
- `.claude/reports/`

### Why

The user explicitly uses Codex and Claude as a coordinated long-running release team. These files preserve task boundaries, constraints, reports, and handoff evidence.

### Review Carefully

Before committing, scan `.claude/reports/` and `.claude/tasks/` for accidental device IDs, tokens, or raw credentials. Current scans found no raw private-key/cloud-token patterns, but this group should remain reviewed because it contains operational history.

## Group 4 · Website / Mini Program / AI / Tooling Source

**Risk:** Medium  
**Commit message:** `feat: baseline Kwils website miniapp and AI tooling`

### Include

- `.github/`
- `ai/` except ignored `ai/reference/**/repo/`
- `app/`
- `cloud/`
- `components/`
- `deploy/`
- `lib/`
- `miniprogram/`
- `next-env.d.ts`
- `next.config.js`
- `package-lock.json`
- `package.json`
- `packages/`
- `postcss.config.js`
- `project.config.json`
- `public/`
- `scripts/`
- `tailwind.config.ts`
- `tools/` excluding local virtual environments and user-decision datasets/videos listed below
- `tsconfig.json`
- `vercel.json`

### Why

These files are the website, mini program, AI/tooling source, CI/deployment scripts, shared packages, and product support code.

### Do Not Include In This Group

- `.next/`
- `node_modules/`
- `out/`
- `out 2/`
- `tsconfig.tsbuildinfo`
- `.vercel/`
- generated preview and QA folders

## Group 5 · Ambiguous Media / Reference Assets Requiring User Decision

**Risk:** Medium to High  
**Commit message if approved:** `assets: add approved Kwils media and training references`

### Needs Product Decision Before Commit

> 2026-07-02 second-pass review (Claude): `tools/shuttle-model/dataset|videos`、`ai/datasets/public/`
> 与 `*.pt` 已改为直接 `.gitignore` 忽略,移出本决策清单——videos 里的 200MB 公开赛事视频超过
> GitHub 单文件 100MB 硬限制(批准提交会让 push 失败),dataset/公开训练集/预训练权重均可由脚本
> 重建或重新下载。脚本与 `.gitkeep` 骨架保持可提交。如需版本化其中某项,显式改 `.gitignore`。

- `videos/kwils-hero-film/`
- `assets/`
- `public/assets/`
- top-level rendered images:
  - `kwils-desktop-v2-horizontal.png`
  - `kwils-desktop-v2-story.png`
  - `kwils-desktop-v2-top.png`
  - `kwils-desktop.png`
  - `kwils-mobile.png`
  - `kwils-v3-opening.png`
  - `kwils-v3-product.png`
  - `kwils-v3-story.png`
  - `kwils-v4-gear.png`
  - `kwils-v4-opening.png`
  - `kwils-v4-product.png`
  - `kwils-v5-opening.png`
- `羽毛球智能多视角录像系统_重构计划书.docx`
- `pdf_extract.txt`
- `revised_plan_text.txt`
- `CURRENT_MEDIA_MODULE_AUDIT.md`
- `MEDIA_REBUILD_PHASE1.md`
- `build_revised_plan.py`
- `generate_assets.py`

### Why

These may be useful product references, training assets, generated visuals, or planning artifacts. They should not be blindly included in the first source baseline because media and documents can carry licensing, size, provenance, or privacy risk.

## Explicit Do-Not-Commit Paths

- `.DS_Store`
- `.media-cache/`
- `.next/`
- `.playwright-cli/`
- `.vercel/`
- `apps/admin/.next/`
- `apps/admin/node_modules/`
- `apps/admin/tsconfig.tsbuildinfo`
- `docx_preview/`
- `docx_render/`
- `ios/.DS_Store`
- `ios/KwilsApp/Kwils.xcodeproj/project.xcworkspace/xcuserdata/`
- `ios/KwilsApp/Kwils.xcodeproj/xcuserdata/`
- `node_modules/`
- `out/`
- `out 2/`
- `output/`
- `runs/`
- `server/.env`
- `server/data/`
- `server/dist/`
- `server/node_modules/`
- `tools/shuttle-model/.venv/`
- `tools/shuttle-model/videos/`(200MB 公开赛事视频,超 GitHub 单文件硬限;指引 txt 除外)
- `tools/shuttle-model/dataset/`(由脚本从视频再生成)
- `ai/datasets/public/`(公开训练集,约 36MB;`.gitkeep` 骨架除外)
- `*.pt`(公开预训练权重,可重新下载)
- `tsconfig.tsbuildinfo`
- `video_preview/`
- any non-example `.env*`
- real credentials, cookies, private keys, certificates, provisioning profiles, raw device IDs, database dumps, or object-storage dumps

## Pre-Commit Verification Script Proposal

Run from `/Users/kwils/Documents/New project`. These commands do not commit, push, deploy, or print secret values.

```bash
set -euo pipefail

npm run verify:opening
npm run verify:gate

cd apps/admin
npm run typecheck
npm test
npm run build
npm run browser-smoke
npm run browser-smoke:live-local
cd ../..

cd server
npm run typecheck
npm test
npm run build
cd ..

bash -n ios/KwilsApp/scripts/device-field-qa.sh
bash -n ios/KwilsApp/scripts/local-smoke.sh

git check-ignore -v \
  output/ \
  'out 2/' \
  docx_preview/ \
  docx_render/ \
  video_preview/ \
  .media-cache/ \
  .playwright-cli/ \
  tools/shuttle-model/.venv/ \
  server/.env \
  ios/KwilsApp/Kwils.xcodeproj/xcuserdata/example.xcuserdatad/UserInterfaceState.xcuserstate

for path in apps/admin/app server/src ios/KwilsApp/Kwils docs app components lib packages .codex/skills .claude/tasks; do
  if git check-ignore -q "$path"; then
    echo "ERROR: core path is ignored: $path" >&2
    exit 1
  fi
done

rg -l --hidden \
  --glob '!.git/**' \
  --glob '!node_modules/**' \
  --glob '!apps/admin/node_modules/**' \
  --glob '!server/node_modules/**' \
  --glob '!**/.next/**' \
  --glob '!server/data/**' \
  --glob '!runs/**' \
  --glob '!output/**' \
  --glob '!docx_preview/**' \
  --glob '!docx_render/**' \
  --glob '!video_preview/**' \
  --glob '!.media-cache/**' \
  --glob '!.playwright-cli/**' \
  --glob '!tools/shuttle-model/.venv/**' \
  --glob '!ai/reference/**/repo/**' \
  -e 'AKIA[0-9A-Z]{16}' \
  -e '-----BEGIN (RSA |EC |OPENSSH |DSA |)?PRIVATE KEY-----' \
  -e 'sk-[A-Za-z0-9_-]{20,}' \
  -e 'xox[baprs]-[A-Za-z0-9-]{10,}' \
  -e 'gh[pousr]_[A-Za-z0-9_]{20,}' \
  -e 'AIza[0-9A-Za-z_-]{20,}' \
  apps ios server .codex .claude docs scripts
```

Expected secret-scan interpretation: zero raw private-key/cloud-token paths. If any path appears, inspect manually without printing matched values and classify it as fixture, placeholder, or real secret. Real secret means stop and rotate.

## Remaining Approval Needed

- User approval before any first baseline commit.
- User approval before any remote/private GitHub repository creation.
- User decision on ambiguous media, training data, generated images, and planning documents.
- Production admin URL/QA credentials before production browser smoke.
- Seven manual Field QA evidence items before release gate can move from NOT READY.
