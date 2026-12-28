# Community Phase 5 — 后端接口需求清单

日期：2026-12-06 · 起草：社区会话 · 依据：`CommunityInteractions.md` 中 22 个 PARTIAL 项。
对照代码：`server/src/routes/product.routes.ts`、`server/src/db/database.ts`、`server/schema.sql`（本次只读，未改动）。

状态说明：
- **已具备**：现有 server 代码已实现，只差在 staging 上验证。
- **缺口**：需要后端改动。
- **待验证**：需要 staging 证据。

所有路由都要求 `authenticated`。错误响应使用现有 `AppError(status, code, message)` 结构；客户端按 HTTP 状态映射为 `APIError`，并直接显示 `message`。

## 1. Feed：附近 / 最新（C04、C05）

| 路由 | 参数 | 现状 | 需求 |
|---|---|---|---|
| `GET /community/nearby/feed` | `limit≤24`、`cursor`、`city≤80`、`category` | 已具备（按 `post.location` 子串匹配城市）。不传 `city` 时返回所有带地点的帖子 | ① 返回字段补 `appliedCity`（实际使用的城市；为 null 表示未按城市过滤），客户端据此如实显示，避免把“所有带地点的帖子”说成“附近”。② 城市匹配建议改为结构化的 `city` 字段，不再用子串匹配 |
| `GET /community/latest/feed` | `limit`、`cursor`、`category` | 已具备（用户帖子与资讯合并后按 `createdAt DESC, id` 排序） | 资讯卡与用户帖混排的规则写进 API.md |
| 全部 feed | `cursor` | **缺口**：`rankedPage` 的游标是 `{afterId}`。如果 afterId 对应的帖子被删除、隐藏或屏蔽，`start` 会回到 0，导致重复翻页甚至死循环（客户端虽然按 ID 去重，但会一直请求） | 游标改为稳定排序键，例如 `(createdAt, id)` 或 `(rankScore, id)`。找不到锚点时返回 `400 INVALID_CURSOR`，客户端收到后从头刷新 |

## 2. 分类筛选（C10–C15）

| 项 | 现状 | 需求 |
|---|---|---|
| `category` 参数 | **缺口**：`feedQuerySchema` 是普通 zod object，会**静默丢弃** `category`，四个 feed 都返回未过滤的结果 | 四个 feed 的 query schema 加上 `category: z.enum(["match","training","highlight","tutorial","equipment_review","lifestyle"]).optional()`。非法值返回 `400 VALIDATION_ERROR` |
| 过滤口径 | 客户端目前是本地兜底（`matchesCategory`：按 `PostType` 加中文标签子串） | 服务端定义“帖子 → 分类”的映射（建议用 `posts.category` 字段加话题标签），写进 API.md；与客户端口径不一致时以服务端为准 |
| 分页 | 服务端不过滤时，客户端本地过滤后页面会稀疏甚至为空 | 先过滤、再分页、再生成游标，保证 `hasMore` 准确 |

## 3. 搜索（C06、C08、C70）

| 路由 | 参数 | 现状 | 需求 |
|---|---|---|---|
| `GET /community/search` | `query`：1–80 字符 | 已具备：返回 `posts`（≤30，已排除隐藏/屏蔽/未就绪内容）、`topics`（≤20）、`users` | ① `LIKE` 查询要对 `%`、`_` 做转义（目前用户输入的 `%` 会被当成通配符）。② 增加 `cursor`/`limit` 分页。③ 超过 80 字符时返回 `400 VALIDATION_ERROR`（客户端已在本地截断到 80） |
| 话题跳转（评估） | 结果只读 | 需要 `GET /community/topics/:slug/feed?cursor=`（游标规则同 §1） |
| 用户跳转（评估） | 结果只读 | 需要 `GET /community/users/:id` 和 `GET /community/users/:id/posts?cursor=`，并遵守屏蔽关系（被屏蔽时返回 `404 USER_NOT_FOUND`） |

## 4. 隐藏 / 举报 / 屏蔽 / 删除（C30–C37、C40）

| 路由 | 请求 | 现状 | 需求 |
|---|---|---|---|
| `POST /posts/:id/hide` | 无 body | 已具备：`hidden_posts` 主键 `(user_id, post_id)` 加 `INSERT OR IGNORE`，具备幂等；feed 和搜索已过滤 | 返回 `{hidden:true}`；帖子不存在时返回 `404 POST_NOT_FOUND`（已具备） |
| `POST /posts/:id/report` | `{reason: spam\|harassment\|unsafe\|copyright\|other, detail?}` | 基本具备：`community_reports` 有 `UNIQUE(reporter_id, post_id, reason)` | **缺口**：重复举报时 `INSERT OR IGNORE` 不写入，但仍返回一个新生成的随机 `id` 和 `201`。需要返回已有记录（`200`，并带 `duplicate:true`），或返回 `409 REPORT_DUPLICATE`。另外需要一个审核侧的处理入口（Admin），否则 `status:"pending"` 永远不会变化 |
| `POST /community/users/:id/block` | 无 body | 已具备：`user_blocks` 主键 `(blocker_id, blocked_id)`；屏蔽自己或用户不存在时返回 `400 USER_BLOCK_NOT_ALLOWED` | 自己和不存在的用户建议分成两个错误码：`400 SELF_BLOCK_NOT_ALLOWED` / `404 USER_NOT_FOUND`。屏蔽后是否自动取消关注要明确定义 |
| `DELETE /posts/:id` | — | 已具备：只能删除本人帖子（否则 `404 POST_NOT_FOUND`），返回 `originalRecordingPreserved:true`，并释放没有其他引用的社区 rendition | 保持返回 `originalRecordingPreserved`。**客户端现在只在该字段为 true 时才提示“原始录像已保留”**。rendition 清理失败（目前被 catch 吞掉）时需要后台重试任务与监控 |

## 5. 分享（C27、C46）

| 项 | 现状 | 需求 |
|---|---|---|
| `kwils://post/{id}` | 客户端已实现，`AppRoute` 能解析 | 无后端需求 |
| `https://kwils.app/community/posts/{id}` | 未实现 | 平台/今日负责：Associated Domains 加 `apple-app-site-association`（`applinks` 包含 `/community/posts/*`），以及 `AppRoute` 的 HTTPS 解析；Web 端给未装 App 的用户提供落地页。属于平台层，不在社区客户端范围内 |

## 6. 唯一约束与原子发布

| 约束 | 现状（`server/schema.sql`） |
|---|---|
| likes | `post_likes PRIMARY KEY (post_id, user_id)` — 已满足 |
| collections | `post_favorites PRIMARY KEY (post_id, user_id)` — 已满足 |
| follows | `follows PRIMARY KEY (follower_id, following_id)` — 已满足；自我关注由路由拒绝（`400 SELF_FOLLOW_NOT_ALLOWED`） |
| hides / blocks / reports | 见 §4 — 已满足 |

`POST /posts` 原子校验：**已具备**。`createPost` 在 `BEGIN IMMEDIATE` 事务中执行以下校验：
- 视频帖必须 `mediaVariant == "community_playback"`，否则返回 `409 COMMUNITY_PLAYBACK_REQUIRED`。
- 引用的 rendition 必须属于当前用户且 `status='ready'`，否则返回 `409 COMMUNITY_MEDIA_NOT_READY`。
- 图片必须已上传并归属当前用户，否则返回 `409 COMMUNITY_IMAGE_NOT_READY`。
- 图片数量必须是 1–6 张，否则返回 `400 COMMUNITY_IMAGE_MEDIA_INVALID`。

待补：
- ① 校验 `sourceAssetId`/`sourceSessionId` 归属当前用户（目前只校验 `videoId`）。
- ② 客户端重试时需要幂等：建议支持 `Idempotency-Key` 请求头，同一个 key 重复提交时返回同一条帖子。
- ③ 响应中必须包含 `publicationStatus`。客户端已在 `publicationStatus != published` 时抛错并保留草稿。

## 7. 验证需求（staging）

以下每条都需要提供 staging 请求和响应的证据，才能把对应 PARTIAL 改为 REAL：
1. 每个分类筛选只返回对应分类的内容，且翻页稳定。
2. 翻页过程中删除、隐藏锚点帖子后，不出现重复或死循环。
3. 搜索包含 `& + = % _ #` 字符时结果正确。
4. 重复举报的行为符合 §4 的定义。
5. 屏蔽后，四个 feed、搜索和详情都不再出现被屏蔽用户的内容。
6. 删除帖子后原始录像仍在，rendition 的引用计数正确。
7. 发布时 rendition 未就绪会被拒绝（409），且草稿保留。
