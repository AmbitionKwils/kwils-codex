# Profile / Platform Phase 5 interaction audit

Scope: mounted `ReferenceProfileView` through `AppShell`, its destination views, and `AuthenticationView`. `ProfileView.swift` is historical/mixed and is not counted. Preview overrides and test mocks are not production evidence. Source snapshot: 2026-11-02.

Shared change rationale: `MediaStore` is the runtime composition point consumed by Record, Community and Profile. Its local AI client generated success text without analyzing media; the runtime now excludes it, including restored provider metadata. The fake waveform implementation remains available to explicit tests only; the runtime returns no waveform until a PCM reader exists. Cloud AI still requires the real API and can fail. No capture path was changed.

Legend: `A` = authenticated; `G` = guest allowed; `N` = network required; `L` = local; `E` = entitlement checked by existing service; `-` = none. `UI` means a mounted navigation/action UI test is required, `UT` means a repository/model test, `Manual` means device or service verification. Analytics `-` means no click telemetry is currently emitted; this is intentional without consent. `PARTIAL` means code path exists but the requested runtime test has not passed. `BLOCKED` means required backend/OS capability or build input is absent. Each row has an independent control ID.

| Screen | Control ID | Visible Label | Interaction Type | User Intent | Action Owner | ViewModel Method | Service/Repository | Navigation Route | Enabled Rule | Loading | Success | Error/Recovery | Offline | Auth | Entitlement | Analytics | Test Requirement | Implementation Status |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Auth | auth.close | 关闭 | Button | Dismiss | Account | dismiss | - | Back | Always | - | Dismiss | - | L | G | - | - | UI | PARTIAL |
| Auth | auth.loginTab | 登录 | Button | Select login | Account | mode | - | Same | Idle | - | Form shown | - | L | G | - | - | UI | PARTIAL |
| Auth | auth.registerTab | 注册 | Button | Select registration | Account | mode | - | Same | Idle | - | Form shown | - | L | G | - | - | UI | PARTIAL |
| Auth | auth.account | 8 位数字账号 | TextField | Enter ID | Account | accountNumberBinding | - | Same | 8 digits | - | Valid input | Filter nonnumeric | L | G | - | - | UI | PARTIAL |
| Auth | auth.password | 密码至少 8 位 | SecureField | Enter secret | Account | password | - | Same | 8+ chars | - | Valid input | Validation | L | G | - | - | UI | PARTIAL |
| Auth | auth.submit | 登录 / 注册并登录 | Button | Authenticate | Account | submit | AuthService | Dismiss | Valid, idle | Spinner | Session | Inline error, retry | N | G | - | - | UT+UI+Manual | PARTIAL |
| Profile | profile.notifications | 通知图标 | Button | Read notifications | Profile | openNotifications | AppStore | Notifications | Always | Destination | List | Destination error | N | G | - | - | UI | PARTIAL |
| Profile | profile.settings | 设置图标 | Button | Open settings | Profile | route | - | Settings | Always | - | Destination | - | L | G | - | - | UI | PARTIAL |
| Profile | profile.login | 登录 / 注册 | Button | Authenticate | Account | requestAuthentication | AppStore | Auth | Guest | Sheet | Auth state | Inline auth error | N | G | - | - | UI | PARTIAL |
| Profile | profile.identity | 头像 / 个人主页 | Button | View profile | Profile | route | ProfileRepository | Personal home | Always | Destination | Identity | Load failure | N | G | - | - | UI | PARTIAL |
| Profile | profile.sports | 羽毛球生涯 | Button | View career & training stats | Profile | route + reloadLocalCareerSnapshot | ProfileCareerLocalLoader + SportsAnalyticsRepository | Sports | Always | Load | Real local session/score aggregate + remote fallback | Corrupted-file warning / remote retry | L+N | G | - | - | UT+UI | PARTIAL |
| Profile | profile.membership | Kwils Pro | Button | View membership | Entitlement | route | SubscriptionRepository | Membership | Always | Load | Real subscription | Unavailable state | N | A | E | - | UI+Manual | PARTIAL |
| Profile | profile.cloud | 云空间 | Button | Manage storage | Upload | route | CloudUsageRepository | Cloud | Always | Load | Usage/assets | Error, retry | N | A | E | - | UI+Manual | PARTIAL |
| Profile | profile.works | 我的作品 | Button/Link | Open library | Profile | openLibrary | MediaStore | Library | Always | Destination | Assets | Empty state | L | G | - | - | UI | PARTIAL |
| Profile | profile.favorites | 我的收藏 | Link | View saved posts | Profile | destination | AppStore | Favorites | Always | Load | Saved list | Empty/error | N | A | - | - | UI | PARTIAL |
| Profile | profile.games | 我的球局 | Link | View matches | Profile | destination | Existing asset detail | Games | Always | - | Empty/unknown | No repository | N | A | - | - | UI | BLOCKED |
| Profile | profile.orders | 我的订单 | Link | View orders | Profile | destination | Existing asset detail | Orders | Always | - | Empty/unknown | No repository | N | A | - | - | UI | BLOCKED |
| Profile | profile.devices | 我的设备 | Button | Manage bindings | Device Management | route | DeviceBindingRepository | Devices | Always | Load | Bindings | Error message | N | A | - | - | UT+UI | PARTIAL |
| Profile | profile.activities | 活动记录 | Link | View jobs | Platform | destination | Existing asset detail | Activities | Always | - | Empty/unknown | No shared job feed | N | A | - | - | UI | BLOCKED |
| Profile | profile.logout | 退出登录 | Button | End session | Account | logout | AuthService | Profile | A | No spinner | Guest state | No visible retry | N | A | - | - | UT+UI | PARTIAL |
| Settings | settings.notifications | 消息通知 | Button | View notices | Profile | openNotifications | AppStore | Notifications | Always | Destination | List | Destination error | N | G | - | - | UI | PARTIAL |
| Settings | settings.account | 账号与安全 | Link | Manage account | Account | destination | AuthService | Account | Always | - | Details | Auth failure | N | G | - | - | UI | PARTIAL |
| Settings | settings.privacy | 隐私 | Button/Link | Manage consent | Account | route | PrivacyRepository | Privacy | Always | Load | Saved prefs | Error, retry | N | A | - | - | UI | PARTIAL |
| Settings | settings.recording | 录制偏好 | Link | Review preferences | Profile | destination | - | Recording prefs | Always | - | Read-only copy | No controls | L | G | - | - | UI | BLOCKED |
| Settings | settings.storage | 存储管理 | Link | Manage cloud | Upload | destination | CloudUsageRepository | Cloud | Always | Load | Assets | Error, retry | N | A | E | - | UI | PARTIAL |
| Settings | settings.cache | 缓存 | Link | Manage cache | Platform | destination | - | Cache | Always | - | Read-only copy | No clear action | L | G | - | - | UI | BLOCKED |
| Settings | settings.feedback | 帮助反馈 | Link | Send feedback | Account | destination | - | Feedback | Always | - | Read-only copy | No submit path | N | G | - | - | UI | BLOCKED |
| Settings | settings.about | 关于 Kwils | Link | Read version | Profile | destination | Bundle | About | Always | - | Details | - | L | G | - | - | UI | PARTIAL |
| Device list | devices.add | 添加设备 | Link | Pair Edge | Device Management | destination | DeviceDiscoveryService | Pairing | A | Searching | Discovery | Manual code fallback | L+N | A | - | - | UI+Manual | PARTIAL |
| Pairing | pair.select | 发现设备 | Button | Choose Edge | Device Management | selected | DeviceDiscoveryService | Same | Discovered | - | Selected | Manual ID fallback | L | A | - | - | UI | PARTIAL |
| Pairing | pair.code | 6 位一次性配对码 | TextField | Enter challenge | Device Management | code | DeviceBindingRepository | Same | 6 chars | - | Valid input | Backend rejects invalid | L | A | - | - | UI | PARTIAL |
| Pairing | pair.submit | 验证并绑定 | Button | Bind device | Device Management | pair | DeviceBindingRepository + EdgeGatewayClient | Same | Valid, idle | Verifying | Bound + credential note | Failed state, retry | N | A | - | - | UT+UI+Manual | PARTIAL |
| Device detail | device.rename | 保存昵称 | Button | Rename | Device Management | rename | DeviceBindingRepository | Same | Nonempty, idle | Operation state | Confirmed name | Error, retry | N | A | - | - | UT+UI | PARTIAL |
| Device detail | device.diagnostics | 运行诊断 | Button | Get report | Device Management | runDiagnostics | DeviceBindingRepository | Same | Capability, idle | Operation state | Report | Error, retry | N | A | - | - | UT+UI+Manual | PARTIAL |
| Device detail | device.unbind | 解除绑定 | Button/Alert | Revoke ownership | Device Management | revoke | DeviceBindingRepository + Keychain | Same | A, idle | Operation state | Revoked | Error, retry | N | A | - | - | UT+UI | PARTIAL |
| Sports | sports.range | 时间范围 | Picker | Select 7/30/90/all | Profile | onSelectRange + refreshSports | ProfileCareerAggregator + SportsAnalyticsRepository | Same | Always | Load | 7/30/90/all local bucketed career summary + Swift Charts trend | Honest empty/corrupted-file recovery | L+N | G | - | - | UT+UI | PARTIAL |
| Privacy | privacy.visibility | 默认录像可见性 | Picker | Set default | Account | draft | PrivacyRepository | Same | A | Save button | Server value | Rollback on fail | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.autoUpload | 自动上传云端 | Toggle | Consent upload | Account | draft | PrivacyRepository | Same | A | Save button | Server value | Rollback on fail | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.analysis | 允许未来录像进入 AI 分析 | Toggle | Consent AI | Account | draft | PrivacyRepository + AnalysisConsentStore | Same | A | Save button | Future sessions only | Rollback on fail | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.reuse | 允许 Community 再利用 | Toggle | Consent reuse | Account | draft | PrivacyRepository | Same | A | Save button | Server value | Rollback on fail | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.location | 位置共享 | Toggle | Share location | Account | draft | PrivacyRepository | Same | A | Save button | Server value | Rollback on fail | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.analytics | 产品分析数据同意 | Toggle | Consent metrics | Account | draft | PrivacyRepository | Same | A | Save button | Server value | Rollback on fail | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.save | 保存隐私偏好 | Button | Persist consent | Account | savePrivacy | PrivacyRepository | Same | A, idle | Progress | Confirmed prefs | Draft rollback, retry | N | A | - | - | UT+UI | PARTIAL |
| Privacy | privacy.export | 申请数据导出 | Button | Request export | Account | requestDataExport | DataLifecycleRepository | Same | A, idle | Progress | Job status | Error, retry | N | A | - | - | UT+UI+Manual | PARTIAL |
| Privacy | privacy.delete | 删除账号 / 确认删除 | Button/Alert | Delete account | Account | deleteAccount | DataLifecycleRepository | Same | A, idle | Progress | Job status | Error, retry | N | A | - | - | UT+UI+Manual | PARTIAL |
| Personal home | personal.library | 进入我的作品 | Button | Open works | Profile | openLibrary | MediaStore | Library | Has works | Destination | Assets | Empty state | L | G | - | - | UI | PARTIAL |
| Personal home | personal.record | 开始录制第一条作品 | Button | Capture | Profile | openRecord | AppShell route | Record | No works | Destination | Record UI | Record preflight | L | G | - | - | UI+Manual | PARTIAL |
| Membership | membership.login | 登录后查看真实会员状态 | Button | Authenticate | Account | requestAuthentication | AuthService | Auth | G | Sheet | Session | Inline error | N | G | - | - | UI | PARTIAL |
| Cloud | cloud.refresh | 下拉刷新 | Gesture | Refresh usage | Upload | refreshCloudSpace | CloudUsageRepository | Same | A | Spinner | Updated quota | Error, retry | N | A | E | - | UI | PARTIAL |
| Cloud | cloud.fileDelete | 删除文件图标 | Button | Inspect deletion | Upload | pendingDelete | CloudUsageRepository | Confirmation | A, idle | - | Dialog | Cancel | N | A | - | - | UI | PARTIAL |
| Cloud | cloud.confirmDelete | 删除 | Dialog Button | Delete remote file | Upload | deleteCloudFile | CloudUsageRepository | Same | A, idle | Local lock | Server delete | Visible error, retry | N | A | - | - | UT+UI | PARTIAL |
| Cloud | cloud.cancelDelete | 取消 | Dialog Button | Keep file | Upload | pendingDelete | - | Same | Dialog | - | No deletion | - | L | A | - | - | UI | PARTIAL |
| Cloud | cloud.login | 登录 / 注册 | Button | Authenticate | Account | requestAuthentication | AuthService | Auth | G | Sheet | Session | Inline error | N | G | - | - | UI | PARTIAL |
| Asset detail | asset.openWorks | 打开我的作品 | Button | Open library | Profile | openLibrary | MediaStore | Library | Has works | Destination | Assets | Empty state | L | G | - | - | UI | PARTIAL |
| Asset detail | asset.record | 去录制 | Button | Record first work | Profile | openRecord | AppShell route | Record | No works | Destination | Capture UI | Record preflight | L | G | - | - | UI+Manual | PARTIAL |
| Device list | device.openDetail | 设备卡片 | Link | Inspect binding | Device Management | bindingID | DeviceBindingRepository | Device detail | Bound | Destination | Details | Revoked empty state | N | A | - | - | UI | PARTIAL |

Removed from mounted Auth UI: WeChat login (`ssoNote` only) and Apple login (`AuthService.signInWithApple` throws unavailable). They remain blocked platform capabilities, not counted as active controls. No fake success is exposed.

Verification: `swiftc -frontend -parse` on the five edited Swift files exited 0. Simulator Build exited 65 before compiling this module because `Features/CaptureService.swift` is missing from the repository while referenced by the project. Unit tests executed: 0; UI tests executed: 0. No backend or physical-device verification was run. Matrix above: 56 mounted controls; 50 PARTIAL, 6 BLOCKED, 0 REAL, 0 MOCK, 0 DEAD. The count is limited to the rows above; some alert cancel and nested navigation instances share the same action and are recorded with their parent control.

Remaining work: run physical-device verification and staging backend privacy/pairing/export/delete checks, verify cloud upload interruption and restart, implement feedback and real activity/order/game repositories, wire shared recording preferences (`settings.recording`) and local cache management (`settings.cache`), and connect validated M3 shuttle/smash & calibrated court movement-distance models once model benchmarks reach §3.1 thresholds.

## M5 Career Data Batch 1 Update (2026-12-29)

- Added pure-logic career aggregator `ProfileCareerAggregator` + local loader `ProfileCareerLocalLoader` (`Kwils/Features/ProfileCareerData.swift`), consuming real local recordings (`AppStore.recordings` / `MediaStore.assets`, excluding `.demo`, derived highlight clips, and unbacked `seedDemo()` preview assets) and `<sessionDir>/metadata/analysis.json` (`SessionEvent.scoreChanged` via `BWFScoreTimelineProjector.effectiveScoreEvents(collapseUndonePoints: true)`).
- Mounted career overview card (`profile.sports`) and `ProfileSportsCenterView` (`sports.range`) in `ReferenceProfileView.swift`: aggregates real sessions, win/loss & win rate (completed matches only; unfinished matches tracked separately without polluting win rate), game record (`gamesWon`-`gamesLost`), verified rally count, duration, and 7/30/90-day + all-time calendar-day buckets rendered with Apple `Swift Charts` (semantic bar fallback when `Charts` unavailable; zero third-party dependencies).
- Unavailable AI metrics (`杀球次数`, `移动距离`) are explicitly marked `测试版 · 暂无` with zero fabricated numbers.
- Unit tests (`KwilsTests/ProfileCareerDataTests.swift`) cover empty state, completed singles/doubles matches, undone match-winning/all/cross-game points, unfinished matches, multi-match session restarts, cross-midnight 7/30/90-day window boundaries, demo/derived deduplication, and missing/corrupted `analysis.json` handling.
