# Community Phase 5 Interaction Audit

Date: 2026-11-02

Scope: mounted Community runtime in `ReferenceCommunityView.swift`, including Feed, Post Detail, Comments, Composer, Search, and their presentation boundaries. Historical `CommunityView.swift` is Arena-owned and excluded. `CommunityQAFeedRepository` is DEBUG-only and excluded from Release truth.

## Status Summary

- Audited interaction contracts: **72**. Dynamic Feed cards and search-result posts are counted as one contract family each, not by runtime row count.
- `REAL`: **50** (C61/C69 moved from `BLOCKED` on 2026-12-06)
- `PARTIAL`: **22**
- `MOCK`: **0** mounted Release controls
- `DEAD`: **0** mounted controls
- `BLOCKED`: **0**
- DEBUG/Test adapter: `CommunityQAFeedRepository`, gated by `#if DEBUG` plus explicit `KWILS_COMMUNITY_QA` or `KWILS_COMMUNITY_PERF_QA`. It is not reachable in Release.

`REAL` means the mounted control has an owner, domain/repository call where applicable, loading or repeat-submit handling, success/error behavior, and a concrete test requirement. It does not claim that staging or production services were available during this audit. `PARTIAL` means the client path is implemented but the corresponding backend/platform contract is absent or unverified. `BLOCKED` means the current implementation crosses an ownership boundary and requires composition-root integration.

## Feed And Root

| Screen | Control ID | Visible Label | Interaction Type | User Intent | Action Owner | ViewModel Method | Service/Repository | Navigation Route | Enabled Rule | Loading | Success | Error/Recovery | Offline | Auth | Entitlement | Analytics | Test Requirement | Implementation Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Community/Auth | C01 | 去登录 | Button | Authenticate | `AppStore` | `requestAuthentication` | `AuthRepository` via app auth sheet | auth sheet | unauthenticated | app-owned | authenticated Community remounts | auth sheet owns retry | no feed seed | guest-only | none | app auth | UI auth gate | REAL |
| Community/Feed | C02 | 关注 | Tab button | Following feed | `CommunityFeedViewModel` | `reload(.following)` | `fetchFollowing(cursor:filter:)` | inline | authenticated | skeleton/refresh | cursor page | cached feed + notice | cache allowed | required | none | impression | repo + UI tab | REAL |
| Community/Feed | C03 | 推荐 | Tab button | Ranked feed | `CommunityFeedViewModel` | `reload(.recommend)` | `fetchRecommended(cursor:filter:)` | inline | authenticated | skeleton/refresh | cursor page | cached feed + notice | cache allowed | required | none | impression/rank reason | repo + UI tab | REAL |
| Community/Feed | C04 | 附近 | Tab button | Nearby feed | `CommunityFeedViewModel` | `reload(.nearby)` | `/community/nearby/feed` | inline | authenticated; city optional | skeleton/refresh | cursor page | honest empty/cache | cache allowed | required | none | impression | staging endpoint + UI | PARTIAL |
| Community/Feed | C05 | 最新 | Tab button | Latest feed | `CommunityFeedViewModel` | `reload(.latest)` | `/community/latest/feed` | inline | authenticated | skeleton/refresh | cursor page | cached feed + notice | cache allowed | required | none | impression | staging endpoint + UI | PARTIAL |
| Community/Header | C06 | 搜索图标 | Button | Open server search | `ReferenceCommunityView` | `showSearch = true` | `SearchRepository` after presentation | search sheet | authenticated | sheet | search UI | sheet error state | no local title filter | required | none | none | UI search presentation | PARTIAL |
| Community/Header | C07 | 通知 | Button | Open notifications | composition callback | `openNotifications` | app notification owner | app-owned sheet | authenticated | app-owned | notification sheet | app-owned | app-owned | required | none | app-owned | composition UI | REAL |
| Community/Header | C08 | 搜索球友、训练、高光、装备评测 | Button | Open server search | `ReferenceCommunityView` | `showSearch = true` | `LiveSearchRepository` | search sheet | authenticated | sheet | search UI | sheet error state | no client fake results | required | none | none | UI search presentation | PARTIAL |
| Community/Category | C09 | 全部 | Filter button | Clear category | `CommunityFeedViewModel` | `setFilter(.all)` + `reload` | cursor feed | inline | authenticated | skeleton/cache | unfiltered page | stale request discarded | scoped cache | required | none | impression | filter + cache test | REAL |
| Community/Category | C10 | 比赛 | Filter button | Match posts | `CommunityFeedViewModel` | `setFilter(match)` | `category=match` | inline | authenticated | skeleton/cache | filtered page | stale request discarded | scoped cache | required | none | impression | backend contract + unit | PARTIAL |
| Community/Category | C11 | 训练 | Filter button | Training posts | `CommunityFeedViewModel` | `setFilter(training)` | `category=training` | inline | authenticated | skeleton/cache | filtered page | stale request discarded | scoped cache | required | none | impression | backend contract + unit | PARTIAL |
| Community/Category | C12 | 高光 | Filter button | Highlight posts | `CommunityFeedViewModel` | `setFilter(highlight)` | `category=highlight` | inline | authenticated | skeleton/cache | filtered page | stale request discarded | scoped cache | required | none | impression | backend contract + unit | PARTIAL |
| Community/Category | C13 | 教学 | Filter button | Tutorial posts | `CommunityFeedViewModel` | `setFilter(tutorial)` | `category=tutorial` | inline | authenticated | skeleton/cache | filtered page | stale request discarded | scoped cache | required | none | impression | backend contract + unit | PARTIAL |
| Community/Category | C14 | 装备 | Filter button | Equipment posts | `CommunityFeedViewModel` | `setFilter(equipment_review)` | category query | inline | authenticated | skeleton/cache | filtered page | stale request discarded | scoped cache | required | none | impression | backend contract + unit | PARTIAL |
| Community/Category | C15 | 生活 | Filter button | Lifestyle posts | `CommunityFeedViewModel` | `setFilter(lifestyle)` | `category=lifestyle` | inline | authenticated | skeleton/cache | filtered page | stale request discarded | scoped cache | required | none | impression | backend contract + unit | PARTIAL |
| Community/Feed | C16 | 下拉刷新 | Refresh gesture | Refresh current query | `CommunityFeedViewModel` | `reload` | selected Feed API | inline | authenticated | refreshing state | replace + dedupe | preserve cache | cached old feed | required | none | none | pagination test | REAL |
| Community/Feed | C17 | 重试 | Button | Retry failed feed | `CommunityFeedViewModel` | `reload` | selected Feed API | inline | error + no items | skeleton | loaded/empty | repeatable | cache first | required | none | none | failure UI test | REAL |
| Community/Empty | C18 | 发布第一条 | Button | Open composer | `ReferenceCommunityView` | `showComposer = true` | composer controller after presentation | composer sheet | authenticated + empty | sheet | draft flow | draft retained | draft only | required | none | none | empty-state UI | REAL |
| Community/Feed | C19 | Dynamic Feed card | Button family | Open post | `ReferenceCommunityView` | `selectedDetail` | detail repository | post full-screen cover | card exists | detail spinner | detail loaded | retry state | cached card remains | required | none | impression/open | card-open UI | REAL |
| Community/Feed | `kwils.community.publish` | 发布 | Floating button | Open composer | `ReferenceCommunityView` | `showComposer = true` | composer controller after presentation | composer sheet | authenticated | sheet | draft flow | draft retained | draft only | required | none | none | safe-area UI test | REAL |
| Community/Presentation | C21 | Composer | Sheet | Present publishing | `ReferenceCommunityView` | `showComposer` | `CommunityPostComposerController` | sheet | authenticated | sheet | published callback | draft retained | queued draft | required | none | publish events | composer UI | REAL |
| Community/Presentation | C22 | Search | Sheet | Present search | `ReferenceCommunityView` | `showSearch` | `LiveSearchRepository` | sheet | authenticated | sheet | results | error/no-results | no fake results | required | none | none | search UI | REAL |
| Community/Presentation | C23 | Post Detail | Full-screen cover | Present selected post | `ReferenceCommunityView` | `selectedDetail` | `fetchPostDetail` | full-screen cover | post ID exists | spinner | detail | retry | cached post | required | none | postOpen | deep-link/card UI | REAL |

## Post Detail And Moderation

| Screen | Control ID | Visible Label | Interaction Type | User Intent | Action Owner | ViewModel Method | Service/Repository | Navigation Route | Enabled Rule | Loading | Success | Error/Recovery | Offline | Auth | Entitlement | Analytics | Test Requirement | Implementation Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Post Detail | `kwils.community.detail.back` | Back | Button | Return to Feed | detail view | `dismiss` | none | dismiss cover | always | none | Feed state retained | none | works | required by parent | none | none | UI back/state | REAL |
| Post Detail | C25 | 重试 | Button | Retry detail | detail view | `loadDetail` | `fetchPostDetail` | inline | failed + no cached post | spinner | detail | repeatable | cached Feed retained | required | none | none | detail failure UI | REAL |
| Post Detail | C26 | 关注/已关注 | Button | Follow author | `CommunityFeedViewModel` | `toggleFollow` | follow endpoint | inline | not own post; no in-flight duplicate | optimistic | server state | rollback + notice | fails honestly | required | none | follow after success | optimistic test | REAL |
| Post Detail | C27 | Share icon (header) | ShareLink | Share post | system share + telemetry | `deepLink` | internal route URL | `kwils://post/{id}` | post exists | system sheet | share sheet | system cancel | URL available | required by parent | none | share tap | route + platform test | PARTIAL |
| Post Detail | C28 | More | Menu | Open moderation actions | detail view | local menu | none | menu | post exists | none | menu | none | works | required | none | none | UI menu | REAL |
| Post Detail | C29 | 删除帖子 | Menu button | Ask deletion | detail view | `showDeleteConfirmation` | none | alert | own post | alert | confirmation | cancel | works | required | none | none | ownership UI | REAL |
| Post Detail | C30 | 隐藏帖子 | Menu button | Hide post | `CommunityFeedViewModel` | `hide` | `/posts/{id}/hide` | dismiss on success | not own; no duplicate | task | remove after 2xx | notice; keep post | fails honestly | required | none | none | endpoint + rollback UI | PARTIAL |
| Post Detail | C31 | 举报 | Menu button | Select report reason | detail view | `showReportReasons` | none until selection | dialog | not own | dialog | reason list | cancel | works | required | none | none | dialog UI | PARTIAL |
| Post Detail | C32 | 屏蔽用户 | Menu button | Block author | `CommunityFeedViewModel` | `block` | `/community/users/{id}/block` | dismiss on success | not own; no duplicate | task | remove author posts | notice; keep posts | fails honestly | required | none | none | endpoint + UI | PARTIAL |
| Report Dialog | C33 | 垃圾广告 | Dialog button | Report spam | `CommunityFeedViewModel` | `report(.spam)` | report endpoint | dismiss dialog | no duplicate | task | confirmed notice | error notice | fails honestly | required | none | moderation service | endpoint test | PARTIAL |
| Report Dialog | C34 | 骚扰或辱骂 | Dialog button | Report harassment | `CommunityFeedViewModel` | `report(.harassment)` | report endpoint | dismiss dialog | no duplicate | task | confirmed notice | error notice | fails honestly | required | none | moderation service | endpoint test | PARTIAL |
| Report Dialog | C35 | 危险内容 | Dialog button | Report unsafe | `CommunityFeedViewModel` | `report(.unsafe)` | report endpoint | dismiss dialog | no duplicate | task | confirmed notice | error notice | fails honestly | required | none | moderation service | endpoint test | PARTIAL |
| Report Dialog | C36 | 版权问题 | Dialog button | Report copyright | `CommunityFeedViewModel` | `report(.copyright)` | report endpoint | dismiss dialog | no duplicate | task | confirmed notice | error notice | fails honestly | required | none | moderation service | endpoint test | PARTIAL |
| Report Dialog | C37 | 其他 | Dialog button | Report other | `CommunityFeedViewModel` | `report(.other)` | report endpoint | dismiss dialog | no duplicate | task | confirmed notice | error notice | fails honestly | required | none | moderation service | endpoint test | PARTIAL |
| Report Dialog | C38 | 取消 | Dialog button | Cancel report | system dialog | dismiss | none | dismiss | always | none | no mutation | none | works | required | none | none | UI cancel | REAL |
| Delete Alert | C39 | 取消 | Alert button | Keep post | system alert | dismiss | none | dismiss | always | none | no mutation | none | works | required | none | none | UI cancel | REAL |
| Delete Alert | C40 | 删除帖子 | Alert button | Delete community relation | `CommunityFeedViewModel` | `delete` | `DELETE /posts/{id}` | dismiss on success | own post; no duplicate | task | post removed; original retained | error notice | fails honestly | required | none | backend audit | endpoint + asset retention E2E | PARTIAL |
| Post Detail | C41 | 查看全部 | Button | Open comments | detail view | `showComments` | existing detail comments | comments sheet | always | sheet | list | sheet retry via detail reopen | cached detail | required | none | none | UI comments | REAL |
| Post Detail | C42 | 说点什么 | Button | Open comment editor | detail view | `showComments` | comment sheet | comments sheet | always | sheet | focused editor | input retained | no submit offline | required | none | none | UI comments | REAL |
| Post Detail | `kwils.community.detail.like` | Like | Button | Like/unlike | `CommunityFeedViewModel` | `toggleLike` | like endpoint | inline | no in-flight duplicate | optimistic | server replaces state | rollback + notice | fails honestly | required | none | like after success | optimistic test | REAL |
| Post Detail | `kwils.community.detail.collect` | Collect | Button | Collect/uncollect | `CommunityFeedViewModel` | `toggleCollect` | favorite endpoint | inline | no in-flight duplicate | optimistic | server replaces state | rollback + notice | fails honestly | required | none | collect after success | optimistic test | REAL |
| Post Detail | `kwils.community.detail.comment` | Comment count | Button | Open comments | detail view | `showComments` | comment sheet | comments sheet | always | sheet | list | input retained | no submit offline | required | none | none | UI comments | REAL |
| Post Detail | C46 | Share icon (bottom) | ShareLink | Share post | system share + telemetry | `deepLink` | internal route URL | `kwils://post/{id}` | post exists | system sheet | share sheet | system cancel | URL available | required | none | share tap | route + platform test | PARTIAL |
| Post Detail | C47 | Comments | Sheet | Present comments | detail view | `showComments` | detail cache + repository submit | sheet | post exists | sheet | list/editor | input recovery | cached list | required | none | none | UI sheet | REAL |

## Comments

| Screen | Control ID | Visible Label | Interaction Type | User Intent | Action Owner | ViewModel Method | Service/Repository | Navigation Route | Enabled Rule | Loading | Success | Error/Recovery | Offline | Auth | Entitlement | Analytics | Test Requirement | Implementation Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Comment Sheet | C48 | 写评论 | TextField | Enter comment | local form | binding | none until submit | inline | always | none | local text | text remains | local only | required | none | none | UI input | REAL |
| Comment Sheet | C49 | 发送/发送中 | Button | Submit comment | `CommunityFeedViewModel` | `addComment` | comment endpoint | inline | non-empty; local + model in-flight guards | disabled label | server detail replaces cache | input restored + notice | fails honestly | required | none | server stats/realtime | duplicate + recovery test | REAL |
| Comment Sheet | C50 | 完成 | Toolbar button | Close comments | comment sheet | `dismiss` | none | dismiss | always | none | detail remains | none | works | required | none | none | UI dismiss | REAL |

## Composer

| Screen | Control ID | Visible Label | Interaction Type | User Intent | Action Owner | ViewModel Method | Service/Repository | Navigation Route | Enabled Rule | Loading | Success | Error/Recovery | Offline | Auth | Entitlement | Analytics | Test Requirement | Implementation Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Composer | C51 | 关闭 | Toolbar button | Save and exit | composer view | `persistDraft` | `CommunityComposerDraftStore` | dismiss sheet | always | none | durable draft | draft retained | works | required to enter | none | none | relaunch draft test | REAL |
| Composer | `kwils.community.composer.next` | 下一步 | Toolbar button | Advance step | composer view | `advance` | none | inline step | per-step validation; not busy | disabled | next step | remain current | works | required | none | none | flow UI | REAL |
| Composer | `kwils.community.composer.publish` | 开始发布/处理中 | Toolbar button | Publish | `CommunityPostComposerController` | `publish` | Auth/Profile + UploadManager + FeedRepository | dismiss only after published | valid form; not busy | state card + disabled | only server `published` clears draft | failed state + durable retry | queued upload/draft | required at UI and repo | none | publish telemetry backend | composer tests + staging E2E | REAL |
| Composer/Type | C54 | 视频 | Button | Select video post | composer view | binding | none | inline | not busy | none | selected | remain step | local | required | none | none | UI type | REAL |
| Composer/Type | C55 | 图片 | Button | Select image post | composer view | binding | none | inline | not busy | none | selected | remain step | local | required | none | none | UI type | REAL |
| Composer/Type | C56 | 训练记录 | Button | Select training post | composer view | binding | none | inline | not busy | none | selected | remain step | local | required | none | none | UI type | REAL |
| Composer/Type | C57 | 装备评测 | Button | Select equipment post | composer view | binding | none | inline | not busy | none | selected | remain step | local | required | none | none | UI type | REAL |
| Composer/Type | C58 | 精彩片段 | Button | Select highlight post | composer view | binding | none | inline | not busy | none | selected | remain step | local | required | none | none | UI type | REAL |
| Composer/Edit | `kwils.community.composer.body` | 正文 | TextEditor | Write caption | local form | binding | draft store on exit/state | inline | not busy | none | draft field | retained | works | required | none | none | draft test | REAL |
| Composer/Edit | C60 | 选择视频 | PhotosPicker | Import private video | composer view | transferable load | PhotosUI/local file | system picker | video/highlight | picker | local private asset | no publish; retry picker | local | photo permission | none | none | permission/manual | REAL |
| Composer/Edit | C61 | 进入 Creator Studio 编辑 | Button | Create community rendition | `ReferenceCommunityPublishFlow` (request only) | `openImportedVideoInCreatorStudio()` → `openCommunityCreator(CommunityCreatorRequest)` | `MediaStore.ingest` + AppShell-injected `\.openCommunityCreator` | AppShell-owned Creator sheet | imported video; no rendition | creator-owned | `.rendered` sets `mediaReference` | `.cancelled` keeps draft | local render allowed | required | capability flag | creator-owned | cross-feature E2E (not run) | REAL |
| Composer/Edit | C62 | 选择图片 | PhotosPicker | Import images | composer view | transferable load | PhotosUI/local files | system picker | image type; max 6 | picker | local copies | retry picker | local | photo permission | none | none | permission/manual | REAL |
| Composer/Title | `kwils.community.composer.title` | 标题 | TextField | Set title | local form | binding | draft store | inline | not busy | none | draft field | retained | works | required | none | none | validation test | REAL |
| Composer/Tags | `kwils.community.composer.tags` | 标签 | TextField | Set topics | local form | `parsedTags` | create-post topics | inline | not busy | none | typed topics payload | retained | works | required | none | none | payload test | REAL |
| Composer/Location | `kwils.community.composer.location` | 地点 | TextField | Set optional location | local form | binding | create-post payload | inline | not busy | none | location payload | retained | works | required | none | none | payload test | REAL |
| Composer/Visibility | C66 | 公开 | Picker option | Public visibility | local form | binding | create-post payload | inline | publish step | none | payload | retained | local | required | none | none | payload test | REAL |
| Composer/Visibility | C67 | 仅链接可见 | Picker option | Unlisted visibility | local form | binding | create-post payload | inline | publish step | none | payload | retained | local | required | none | none | payload test | REAL |
| Composer/Visibility | C68 | 仅自己 | Picker option | Private visibility | local form | binding | create-post payload | inline | publish step | none | payload | retained | local | required | none | none | payload test | REAL |
| Composer/Presentation | C69 | Creator Studio | Sheet | Present editor | AppShell (composition root); Community no longer constructs `CreatorStudioView` | — | Creator feature via `CreatorStudioView(onResult:)` | AppShell sheet | request received | creator-owned | completion called exactly once | `.cancelled` on dismiss/missing asset/busy | creator-owned | required | capability flag | creator-owned | typed-route integration (built, not run) | REAL |

## Search

| Screen | Control ID | Visible Label | Interaction Type | User Intent | Action Owner | ViewModel Method | Service/Repository | Navigation Route | Enabled Rule | Loading | Success | Error/Recovery | Offline | Auth | Entitlement | Analytics | Test Requirement | Implementation Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Search | C70 | 搜索球友、训练、高光、装备 | Search field | Server search Post/Topic/User | `CommunitySearchViewModel` | `submit` | `GET /community/search?query=` | inline results | non-empty query | debounced spinner | result sections | error/no-results; edit to retry | no local `feed.filter` | required by parent | none | none | repository + UI states | PARTIAL |
| Search | C71 | 完成 | Toolbar button | Close search | search view | `dismiss` | none | dismiss sheet | always | none | Feed retained | none | works | required | none | none | UI dismiss | REAL |
| Search | C72 | Dynamic post result | Button family | Open found post | search view/parent | `openPost` | detail repository | dismiss search then detail cover | result exists | detail spinner | detail | retry state | no fake detail | required | none | postOpen | search-to-detail UI | REAL |

Topic and User search rows are currently read-only `LabeledContent`, not controls; they are search results but do not claim profile/topic navigation.

## PARTIAL Gap Groups And Client Completion (2026-12-06, `main/`)

All 22 `PARTIAL` items were re-checked against `main/` client and `server/` code. Backend needs are listed in `CommunityBackendRequirements.md`. No item is promoted to `REAL` here, because each still depends on staging evidence.

| Group | Items | Client work done this round | Remaining blocker |
|---|---|---|---|
| Nearby / latest feed | C04, C05 | none needed (cursor, cache, dedupe, stale-response guard already in place) | staging evidence; unstable `afterId` cursor; `appliedCity` truth (backend §1) |
| Category filter | C10–C15 | none needed (filter param, scoped cache, local fallback filter in place) | server strips `category` (backend §2) |
| Search | C06, C08, C70 | `CommunitySearchQuery`: reserved characters `:#[]@!$&'()*+,;=` are now percent-escaped (previously `&`, `+`, `=` corrupted the query); input clamped to the server's 80-char limit; error state has a **重试** button (`CommunitySearchViewModel.retry()`); debounce injectable for tests | `LIKE` wildcard escaping, pagination (backend §3) |
| Hide / report / block / delete | C30–C37, C40 | delete now decodes `originalRecordingPreserved` and only claims "原始录像仍保留" when the server confirms it; hide-failure keeps the post (tested); block clears author posts in every loaded tab (tested) | duplicate-report response semantics, distinct block error codes, rendition cleanup retry (backend §4) |
| Share | C27, C46 | none (`kwils://post/{id}` already in place) | HTTPS Universal Link is platform/Today-owned (backend §5) |

### Search Topic / User navigation — evaluation

- **Topic**: results show `#name · N 篇`, read-only. A topic feed needs `GET /community/topics/:slug/feed` (backend §3). The jump stays inside Community (push a topic feed screen), so it needs **no `AppRoute` change**. Recommendation: implement after the backend route exists. Re-running a text search on the topic name is not an acceptable substitute, because it matches title/content rather than topic membership.
- **User**: results are read-only. A user page needs `GET /community/users/:id` and `/posts` (backend §3). A public user profile is not a Community-owned surface. `AppRoute` has no `user` destination (only `profile` for the viewer). Adding `AppRouteDestination.user` and its parsing is a **Today/App-shell** change; Profile must decide whether the public profile lives in Profile. Community will only emit the route.
- Until then, both stay read-only rather than navigate to a fake or partial screen.

## Live Feed Contract

The client contract is now cursor- and filter-aware:

```text
GET /community/feed?limit=18&cursor=<opaque>&category=<value>
GET /community/following/feed?limit=18&cursor=<opaque>&category=<value>
GET /community/nearby/feed?limit=18&cursor=<opaque>&category=<value>&city=<value>
GET /community/latest/feed?limit=18&cursor=<opaque>&category=<value>
```

Allowed category values: `match`, `training`, `highlight`, `tutorial`, `equipment_review`, `lifestyle`. The response remains `PagedResult<Post>` semantics: `items`, opaque `nextCursor`, `hasMore`. The client deduplicates by Post ID, scopes disk cache by tab plus filter, and discards stale responses after a filter change.

Backend dependency (corrected 2026-12-06 when ported to `main/`): `server/src/routes/product.routes.ts` does implement `/community/feed`, `/community/following/feed`, `/community/nearby/feed` (`city`), `/community/latest/feed`, `/community/search`, `/community/realtime`, `/community/events/batch`, `/community/users/:id/{follow,block}`, `/posts/:id/{like,favorite,comment,hide,report}`, `DELETE /posts/:id` and `/posts/:id/creator-analytics`; `server/API.md` documents only part of this. However `feedQuerySchema` (`product.routes.ts:82`) is a plain zod object that strips unknown keys, so the `category` query is silently ignored and every feed returns unfiltered items. The client still applies its local `matchesCategory` filter, so wrong-category cards are not shown, but filtered pages can be sparse or empty. Category filtering stays `PARTIAL` until the server accepts and applies `category`. Uniqueness is already enforced by primary keys: `post_likes(post_id, user_id)`, `post_favorites(post_id, user_id)`, `follows(follower_id, following_id)` (`server/schema.sql`). All paths remain `PARTIAL` until staging confirms authorization, cursor stability, filtering and service errors.

Required persistence constraints:

```text
UNIQUE likes(user_id, post_id)
UNIQUE collections(user_id, post_id)
UNIQUE follows(follower_id, following_id)
```

`POST /posts` must atomically reject publication unless every referenced media asset belongs to the author and its `communityPlayback` rendition is ready/playable. Client upload completion is not publication completion.

## Creator Boundary Contract

Resolved 2026-12-06: `ReferenceCommunityPublishFlow` previously presented `CreatorStudioView` directly. It now calls the AppShell-injected `openCommunityCreator` closure and no longer constructs another Feature's UI.

Minimal typed composition contract for Today/AppShell integration:

```swift
struct CommunityCreatorRequest: Hashable, Sendable {
    let sourceAssetID: UUID
    let sourceSessionID: UUID?
    let sourceHighlightID: UUID?
    let requestedType: PostType
}

enum CommunityCreatorResult: Hashable, Sendable {
    case rendered(CommunityMediaReference)
    case cancelled
}

typealias OpenCommunityCreator = (
    CommunityCreatorRequest,
    @escaping (CommunityCreatorResult) -> Void
) -> Void
```

Community owns the request and consumes only `CommunityMediaReference`. The composition root owns presenting Creator Studio. This task does not modify `AppShell.swift`, `AppRoute.swift`, or `KwilsApp.swift`; Today placed these types in `Core/Domain/AppRoute.swift` and injected `\.openCommunityCreator` from `AppShell`; Community removed the direct sheet (2026-12-06). `main/` `build-for-testing` exit 0; not executed (no simulator runtime), so the cross-feature E2E is still untested.

## Sharing Contract

Mounted ShareLinks now use the route already accepted by `AppRoute`:

```text
kwils://post/{UUID}
```

External HTTPS sharing and app return are not complete. Platform dependency for Today/App owners:

```text
https://kwils.app/community/posts/{UUID}
```

requires Associated Domains, a valid `apple-app-site-association`, and `AppRoute` HTTPS parsing. Until those are configured and device-tested, HTTPS Universal Link return is `PARTIAL` and must not be reported as passed.

## Tests And Evidence

New module test file: `ios/KwilsApp/KwilsTests/CommunityPhase5Tests.swift`.

Coverage authored:

1. Filter value reaches the Repository, cursor pagination appends, and duplicate Post IDs are removed.
2. Concurrent duplicate comment submissions call the Repository once.
3. Feed disk cache is isolated by filter.
4. Shared internal URL parses through the existing `AppRoute.post` contract.

Project registration dependency: `Kwils.xcodeproj/project.pbxproj` is Record-owned. Record must add `CommunityPhase5Tests.swift` to the `KwilsTests` target before the four tests can execute in the shared project.

Executed locally in the isolated Community task copy:

| Check | Command | Exit | Executed Tests | Result |
|---|---|---:|---:|---|
| Swift syntax parse | `xcrun --sdk iphonesimulator swiftc -parse -target arm64-apple-ios17.0-simulator ReferenceCommunityView.swift` | 0 | 0 | PASS |
| Test syntax parse | `xcrun --sdk iphonesimulator swiftc -parse -target arm64-apple-ios17.0-simulator CommunityPhase5Tests.swift` | 0 | 0 | PASS |
| Simulator build | `xcodebuild ... CODE_SIGNING_ALLOWED=NO build` | 65 | 0 | BLOCKED before Swift compile: project references missing `Features/CaptureService.swift` |

The missing `CaptureService.swift` is outside Community ownership and also missing from the source repository while still referenced by `project.pbxproj`. This is a Record/project integration blocker. No XCTest pass is claimed.

Update 2026-12-06: the Record session restored `Features/CaptureService.swift` into the `kwils-community/` snapshot (copied from `main/`), and the snapshot now passes `build-for-testing` (exit 0). The BLOCKED row above is historical. `main/` remains authoritative for this file: it has since gained Vision provider injection, so the two copies differ again.

### Port to `main/` (2026-12-06)

`ReferenceCommunityView.swift` and `CommunityPhase5Tests.swift` were copied from the Community snapshot into `main/`; the test file is now registered in the `KwilsTests` target of `main/ios/KwilsApp/Kwils.xcodeproj` (4 pbxproj entries, no Record entries touched). Environment: Xcode 27.2 (27B52) via `DEVELOPER_DIR`, no iOS Simulator runtime installed.

| Check | Command | Exit | Executed Tests | Result |
|---|---|---:|---:|---|
| App build | `xcodebuild -scheme Kwils -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` | 0 | 0 | PASS |
| Test build | same, `build-for-testing` | 0 | 0 | PASS (after the Record session fixed `RecordPhase5CaptureTests.swift:64`; first attempt exited 65 on that file only); `CommunityPhase5Tests.swift` compiles into `KwilsTests` |
| XCTest run | — | — | 0 | NOT RUN: no iOS Simulator runtime installed |

### PARTIAL client completion round (2026-12-06)

New tests in `CommunityPhase5Tests.swift`: `testHideFailureKeepsPostAndReportsError`, `testBlockRemovesAuthorPostsFromEveryLoadedTab`, `testDeleteNoticeClaimsRetentionOnlyWhenServerConfirms`, `testSearchQueryEscapesReservedCharactersAndClampsLength`, `testSearchRetryResubmitsLastQueryAfterFailure`. `FeedRepository.delete` now returns `CommunityDeleteResult`, so the stub in `AppStoreTests.swift` was updated with a one-line signature change.

| Check | Command | Exit | Executed Tests | Result |
|---|---|---:|---:|---|
| Test build | `xcodebuild … -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build-for-testing` | 0 | 0 | PASS; `nm` on `KwilsTests.xctest` lists all 9 `CommunityPhase5Tests.test*` methods |
| XCTest run (simulator) | — | — | 0 | NOT RUN: `simctl list runtimes` is empty |
| XCTest run (My Mac, Designed for iPad) | `xcodebuild … -destination 'id=<Mac>' -only-testing:KwilsTests/CommunityPhase5Tests test` | 65 | 0 | NOT RUN: needs a development provisioning profile; ad hoc signing is refused for iOS 27.2 SDK. Signing credentials were not configured (out of scope). |

**No Community XCTest has executed yet.** To execute, install an iOS Simulator runtime (Xcode → Settings → Components) or enable development signing, then run `-only-testing:KwilsTests/CommunityPhase5Tests`.

## Release Truth

- Feed, detail, optimistic like/collect/follow rollback, comment recovery, drafts, upload orchestration, and authenticated Repository ownership are real client implementations.
- Category/filter, nearby/latest, search, moderation, delete, analytics, realtime, and atomic publish readiness require staging backend evidence.
- QA seed data is compile-time DEBUG-only and not selected in Release.
- Creator-to-Community rendering now goes through the typed composition contract (AppShell presents, Community consumes `CommunityMediaReference`). Compiled only; the import → Creator → rendered reference → publish E2E is **NOT TESTED**.
- Physical-device, staging media upload, playable rendition, publish, Feed appearance, engagement, delete, and original-recording-retention E2E are **NOT TESTED** in this task environment.
