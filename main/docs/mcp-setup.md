# Kwils MCP Setup Notes

This project can use MCP, but external MCP servers should be enabled deliberately. Do not install unknown MCP packages, write secrets into config files, connect production databases, or trigger paid APIs without explicit approval.

## Current Environment

Checked on 2026-05-27.

- Codex MCP support: available.
- Active global MCP server found in `~/.codex/config.toml`: `node_repl`.
- Project MCP resources returned by the current session: none.
- Browser plugin is enabled separately from MCP.
- Project template created: `.codex/mcp.example.toml`.

## Recommended MCP Servers

### Context7 MCP

Purpose:

- Look up current framework/API docs while working on Next.js, React, Tailwind, WeChat ecosystem notes, or backend libraries.

Status:

- Not enabled automatically.
- Template entry exists in `.codex/mcp.example.toml`.

Approval needed:

- Allow `npx -y @upstash/context7-mcp`.
- Add `CONTEXT7_API_KEY` only if a paid/authorized Context7 plan requires it.

Cost/key risk:

- May require an API key depending on usage/plan.
- Do not hardcode the key.

Reference:

- Context7 installation docs: https://context7.com/docs/installation

### Playwright MCP

Purpose:

- Open the website in a browser.
- Check UI, responsive behavior, buttons, forms, console errors, screenshots, and visual regressions.

Status:

- Not enabled as MCP automatically.
- The repository can already use local Playwright checks through the existing Playwright skill/runtime.
- Template entry exists in `.codex/mcp.example.toml`.

Approval needed:

- Allow `npx @playwright/mcp@latest` if you want MCP-based browser control.

Cost/key risk:

- No API key by default.
- It can open browsers and interact with local/remote sites, so use it only on approved targets.

Reference:

- Playwright MCP configuration docs: https://playwright.dev/mcp/configuration/options

### GitHub MCP

Purpose:

- Work with GitHub issues, branches, diffs, PRs, and repository metadata if Kwils is hosted on GitHub.

Status:

- Not enabled automatically.
- Recommended only after the repository is on GitHub and you approve auth.

Approval needed:

- OAuth or token authorization.
- Scope should be least privilege: repository access only as needed.

Cost/key risk:

- Usually no direct API cost.
- Tokens can modify code, issues, PRs, and repository settings depending on scopes.

Reference:

- GitHub official MCP server: https://github.com/github/github-mcp-server

### Figma MCP

Purpose:

- Read future Figma design specs and translate them into website or mini program UI.

Status:

- Not enabled automatically.
- Prefer Figma's official MCP server rather than third-party packages.

Approval needed:

- Figma account authorization.
- For desktop MCP, Figma desktop app and Dev Mode access may be required.
- Remote server endpoint from Figma: `https://mcp.figma.com/mcp`.

Cost/key risk:

- Figma states the remote server is available on all seats/plans, while desktop server access depends on seat/plan. Figma also notes beta features may change.
- Do not use third-party Figma MCP servers without security review.

References:

- Figma Dev Mode MCP guide: https://help.figma.com/hc/articles/32132100833559-Guide-to-the-Dev-Mode-MCP-Server
- Figma developer docs for local server: https://developers.figma.com/docs/figma-mcp-server/local-server-installation/

### Docker/Database MCP

Purpose:

- Later backend-stage database/service debugging.
- Inspect local containers, local databases, or approved staging services.

Status:

- Not enabled automatically.
- Recommended later, after backend architecture is defined.

Approval needed:

- Docker Desktop MCP Toolkit or approved Docker MCP Catalog profile.
- Database connection string with read-only credentials first.
- Explicit approval before connecting to production databases.

Cost/key risk:

- Docker itself may be local, but connected cloud services and databases can incur costs.
- Database MCP can expose or mutate data if permissions are too broad. Use read-only users first.

Reference:

- Docker MCP Catalog and Toolkit docs: https://docs.docker.com/ai/mcp-catalog-and-toolkit/catalog/

## Safe Enablement Process

1. Decide the immediate task.
2. Pick only the MCP server needed for that task.
3. Confirm source and permissions.
4. Put secrets in environment variables or an approved secret manager, not source files.
5. Start with read-only or local-only access.
6. Revoke or disable the MCP server after the task if it is not needed.

## Approval Gates

Ask the user before:

- Installing MCP packages.
- Adding API keys.
- Opening private GitHub repos.
- Connecting Figma files.
- Connecting Docker to remote services.
- Connecting any database.
- Touching production servers.
- Running paid AI/video/cloud APIs.

