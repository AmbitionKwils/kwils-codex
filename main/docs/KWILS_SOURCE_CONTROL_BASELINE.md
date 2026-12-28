# Kwils Source-Control Baseline

Updated: 2026-07-02

## Current Baseline Risk

The repository currently has no clean commit baseline: `git status --short` reports the project tree as almost entirely untracked. This is the highest source-control risk for review, rollback, release packaging, private-repo publishing, and future Claude/Codex handoffs.

No commit or push has been performed in this pass.

## Files Changed By This Baseline Pass

- `.gitignore`
  - Added shared ignore protection for generated QA/research output, local previews, Python virtual environments, Xcode user state, logs, coverage, and result bundles.
  - Preserved `.env.example` and `.env*.example` templates while continuing to ignore real `.env*` files.
- `apps/admin/lib/ai-providers.ts`
  - Replaced `sk-...` shaped demo provider seed keys with obvious non-secret placeholder strings before encryption, reducing false-positive secret scanner risk while preserving mock/provider configuration behavior.
- `docs/KWILS_SOURCE_CONTROL_BASELINE.md`
  - This release-source-control baseline note.
- `.claude/reports/2026-07-02-source-control-release-baseline-report.md`
  - Execution report for this pass.

## File Buckets

### Product Source That Should Be Tracked

- Root website source and config: `app/`, `components/`, `lib/`, `public/`, `scripts/`, `package.json`, `package-lock.json`, `next.config.js`, `tailwind.config.ts`, `tsconfig.json`, `postcss.config.js`, `vercel.json`, `.vercelignore`.
- Admin source: `apps/admin/app/`, `apps/admin/lib/`, `apps/admin/scripts/`, `apps/admin/package.json`, admin tests/config.
- Server source: `server/src/`, `server/tests/`, `server/schema.sql`, `server/package.json`, server docs/config templates.
- iOS source: `ios/KwilsApp/Kwils/`, `ios/KwilsApp/KwilsTests/`, `ios/KwilsApp/scripts/`, project files except `xcuserdata`.
- Project agent config that is intentionally part of the working system: `.codex/skills/`, `.codex/subagents/`, `.codex/mcp.example.toml`, `.claude/tasks/`, `.claude/reports/`.
- Release docs: `docs/`, `README.md`, `AGENTS.md`.

### Release Docs / Reports That Should Be Tracked

- `docs/KWILS_PRODUCT_VISION.md`
- `docs/KWILS_MASTER_ROADMAP.md`
- `docs/KWILS_ENGINEERING_BACKLOG.md`
- `docs/KWILS_RELEASE_GATE.md`
- `docs/KWILS_CURRENT_STATUS.md`
- `docs/KWILS_NEXT_SPRINT_PLAN.md`
- `docs/KWILS_CHANGELOG.md`
- `docs/KWILS_TECH_DEBT.md`
- `docs/KWILS_SOURCE_CONTROL_BASELINE.md`
- `.claude/reports/*.md` when they describe release decisions or verification evidence.

### Generated Build Artifacts That Should Stay Ignored

- `node_modules/`
- `.next/`
- `apps/admin/.next/`
- `out/`
- `dist/`
- `server/dist/`
- `*.tsbuildinfo`
- `server/data/`
- `.vercel/`
- `coverage/`

### Local Machine State That Should Stay Ignored

- `.DS_Store`
- `.media-cache/`
- `.playwright-cli/`
- `docx_preview/`
- `video_preview/`
- `DerivedData/`
- `xcuserdata/`
- `*.xcuserstate`
- `*.xcactivitylog`
- `*.xcresult/`
- `logs/`
- `*.log`

### Evidence Artifacts Not To Commit Blindly

- `runs/`
- `output/`
- screenshots and generated contact sheets under local QA output folders
- any Field QA evidence folders containing device screenshots, local operator notes, or environment summaries

These may be archived through the release-evidence workflow, but should not be committed as raw local artifacts.

### Sensitive / Secret-Risk Files That Must Never Be Committed

- `.env`
- `.env.*` except explicit example templates
- `server/.env`
- real private keys, certificates, provisioning profiles, cookies, tokens, database dumps, or production credentials
- raw iPhone/device identifiers or unredacted `devicectl` JSON output

If any real credential has ever been copied into a tracked file or chat output, rotate it before release.

### Ambiguous Files Requiring User Decision

- `videos/kwils-hero-film/`(hero 影片源工程——建议入库,但请确认)
- top-level exported visual assets such as `kwils-*.png`(12 张,约 10MB)
- the Chinese `.docx` planning file at the repository root + `pdf_extract.txt` / `revised_plan_text.txt` / `build_revised_plan.py` / `generate_assets.py`(一次性规划产物)
- `public/assets/kwils-opening.mp4` 等受保护开场动画资产(仅 32KB;建议入库以获得哈希完整性保护,但因其受 AGENTS.md 最高保护,由用户确认;入库不改变"部署包必须排除受保护资产"的规则)

These may be legitimate product/reference assets, but they include media or document artifacts that should be approved before the first baseline commit.

> 2026-07-02 second-pass update: `tools/shuttle-model/dataset|videos` 与 `ai/datasets/public`、`*.pt`
> 已从"ambiguous"改为**直接忽略**(见下节),不再需要用户逐一决策;如确需版本化其中某项,
> 显式修改 `.gitignore` 即可(忽略是可逆的)。

### Second-Pass Refinement(Claude/Fable 5,2026-07-02,在 Codex 首轮之后)

独立复审首轮基线时发现并修复了三处遗漏,全部只改 `.gitignore`(未删除任何文件):

1. **`tools/shuttle-model/videos/`(约 200MB)与 `dataset/`(约 216MB)从 ambiguous 改为忽略**。
   理由:videos 里唯一大文件是公开赛事视频下载件(200,860KB,**超过 GitHub 单文件 100MB 硬限制**,
   一旦被批准提交会直接让未来 push 失败);dataset 是 `extract_frames.sh` + 自动标注从该视频再生成的
   帧与标签(可重建产物)。脚本与说明(`autolabel.py`/`TRAINING.md`/`CREDITS.txt`/`把视频放这里.txt`
   指引文件)保持可提交。
2. **`ai/datasets/public/`(约 36MB,badminton_challenge 公开训练集)首轮完全漏掉** —— 现已忽略,
   且通过 `!ai/datasets/public/**/` + `!ai/datasets/public/**/.gitkeep` 保留目录骨架。
3. **`*.pt`(`ai/yolov8n.pt`,6.4MB 公开预训练权重,可随时重新下载)** —— 现已忽略。

修复后候选提交集合:**602 个文件、约 35MB**(修复前 3,905 个文件、约 484MB)。
边界验证:上述路径 `git check-ignore` 全部命中;`.gitkeep` 骨架、`tools/shuttle-model` 脚本、
`apps/admin/app`、`server/src`、`ios/KwilsApp/Kwils`、`docs`、`.claude/reports`、`miniprogram`、
两个 `.env.example` 全部确认**未被忽略**;`verify:opening`/`verify:gate` 修复后重跑 PASS;
admin 92/92 测试重跑 PASS(同时验证了首轮的 `ai-providers.ts` 占位符改动,首轮只跑过 typecheck)。

**密钥扫描方法论修正**:本机 zsh 里 `rg` 是 shell 函数,`xargs` 调用会静默失败(`rg 14.1.1` 也没有
`--files-from` 旗标)——曾产生一次假阴性。可靠做法是用系统 `grep -E` 走 `xargs -0`,并先用金丝雀
文件验证扫描机制真的能命中。用该方法对全部 602 个候选中的文本文件重扫:无真实密钥;命中仅为
脱敏负向测试夹具与登录页公开展示的开发测试账号(`accounts.ts`,生产不得复用)。

## Verification Evidence

- `npm run verify:opening`: PASS.
- `npm run verify:gate`: PASS.
- `cd apps/admin && npm run typecheck`: PASS after provider seed placeholder cleanup.
- `git check-ignore -v` confirms generated/local paths are ignored:
  - `output/`
  - `docx_preview/`
  - `video_preview/`
  - `.media-cache/`
  - `.playwright-cli/`
  - `tools/shuttle-model/.venv/`
  - `server/.env`
  - Xcode `xcuserdata`
- `git check-ignore -v` confirms example env templates are not excluded by the `.env*` rule:
  - `server/.env.example`
  - `server/deploy/.env.production.example`
- Core source directories are not ignored:
  - `apps/admin/app`
  - `server/src`
  - `ios/KwilsApp/Kwils`
  - `docs`
  - `.codex/skills`
  - `.claude/tasks`
- Secret-risk scan over trackable source candidates produced no raw private-key/cloud-token patterns. Remaining hits are development fixtures, redaction tests, fake test passwords, or scripts that intentionally read runtime env values without printing them.

## Proposed Commit Groups

Do not commit without user approval. Suggested order:

1. `chore: establish source-control hygiene baseline`
   - `.gitignore`
   - `docs/KWILS_SOURCE_CONTROL_BASELINE.md`
   - `.claude/reports/2026-07-02-source-control-release-baseline-report.md`

2. `chore(admin): replace AI provider seed keys with placeholders`
   - `apps/admin/lib/ai-providers.ts`

3. `docs: preserve release-owner audit trail`
   - existing `docs/`
   - relevant `.claude/tasks/`
   - relevant `.claude/reports/`

4. `feat: baseline product source`
   - root website, admin, server, iOS, mini program, and AI/tooling source after user reviews the ambiguous media/document files.

## Do Not Commit

- ignored generated folders and dependency folders
- `server/.env` or any other real `.env*`
- `runs/`
- `output/`
- `docx_preview/`
- `video_preview/`
- `.media-cache/`
- `.playwright-cli/`
- `tools/shuttle-model/.venv/`
- raw Field QA device evidence
- private credentials, certs, provisioning profiles, raw device IDs, or production database/storage dumps

## Remaining BLOCKED Items

- User approval is still required before creating the first baseline commit or private remote.
- Ambiguous media/reference assets need a product decision before they are committed.
- Production admin URL and QA credentials are still unavailable, so production browser smoke remains BLOCKED.
- Seven manual Field QA evidence items are still missing, so the release gate remains NOT READY.
