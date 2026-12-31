# Release readiness checks

Run the dependency-free, read-only check from the repository root before preparing an iOS release:

```bash
python3 scripts/check-release-readiness.py
```

The script reports `PASS`, `WARN`, or `FAIL` for five mechanical checks:

- all three iOS `Info.plist` configurations contain the required camera, microphone, location, photo-library additions, and local-network usage-description keys;
- `PrivacyInfo.xcprivacy` exists and parses as a plist dictionary;
- every AppIcon entry in `Contents.json` has a file with the declared PNG pixel dimensions;
- `CFBundleShortVersionString` and `CFBundleVersion` use numeric version formats (unexpanded Xcode build variables are reported as `WARN`);
- repository text files do not contain the configured private-key, token, or credential-assignment patterns. Suspected matches are reported by file path only, never by value.

The process exits non-zero when any check is `FAIL`; warnings do not change the exit status. The secret scan is heuristic and cannot prove that a repository is free of credentials. It does not inspect binary media and it is not a substitute for secret scanning, code review, or App Store Connect checks.

## M6 iOS 隐私预检第二批（059）

1. **相机与麦克风**。Debug、Release、Debug-Staging 使用相同文案。`CaptureService` 在准备相机时通过 `AVCaptureDevice` 请求相机和麦克风权限。麦克风被拒后配置无声录像，文案也覆盖专业拍摄的预览和截图。 [Apple 拍摄授权文档](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media)
2. **相册**。社区发布、个人头像、创作封面和回放画中画用 `PhotosPicker` 读取用户选中的素材，移除三套配置的相册读写用途键。回放导出和专业拍摄截图通过 `ShareLink` 交给系统分享面板，保留仅添加用途键供用户选择保存。实测待确认分享面板对视频和截图分别提供的操作。 [Apple PhotosPicker 文档](https://developer.apple.com/documentation/swiftui/view/photospicker%28ispresented%3Aselection%3Amatching%3Apreferreditemencoding%3Aphotolibrary%3A%29)
3. **定位、局域网和通知**。Arena 用 `requestWhenInUseAuthorization()` 获取定位，文案说明地图、搜索起点和手动选城。Release 的场馆和球局数据源仍待接入。`NWBrowser` 使用的 `_kwils._tcp` 已在三套配置中声明。主目标中未发现系统通知授权、调度或 APNs 注册调用。通知入口接入系统通知后再核对授权时机。 [Apple 通知授权文档](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications)
4. **必填原因**。保留 `CA92.1`（应用自己的 `UserDefaults`）、`E174.1`（录制空间预检与低空间安全停录）、`85F4.1`（展示剩余空间）和 `35F9.1`（计分、缩放和推理节流，以及进程内 Edge 模拟使用的时钟）。补 `FileTimestamp / C617.1`，覆盖 `attributesOfItem(atPath:)` 读取包含时间戳的文件属性字典，录像恢复、完整性检查和导出从该字典取应用容器内文件的大小。系统相册选中的视频复制到应用容器后再处理。源码扫描未发现键盘列表 API 或读取用户授权的外部文件时间戳。 [Apple 必填原因 API 文档](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype)
5. **采集数据**。登录用户上传原始录像文件时，音轨可随视频一起进入云端。清单补充与账号关联的 `AudioData`，用途为 App 功能。现有照片或视频、应用交互等条目需由发布负责人按实际启用的上传、社区事件、服务端处理与留存复核，并同步 App Store Connect 标签和隐私政策。 [Apple 数据类型文档](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacycollecteddatatypes/nsprivacycollecteddatatype)
6. **SDK 与归档**。检查 `project.yml`、Xcode 工程链接设置、依赖清单与 App 的 Swift imports，未发现主 iOS 目标链接第三方 SDK。主目标 Resources 阶段包含 `PrivacyInfo.xcprivacy`。在 macOS 生成 Release Archive 后，检查 App 包、内嵌依赖及 Xcode 隐私报告，并用真机验证权限的允许、拒绝、相册导入、分享保存与局域网发现。 [Apple 第三方 SDK 要求](https://developer.apple.com/support/third-party-SDK-requirements/)
7. **脚本实跑**。在 Linux 对 `origin/main` 基线和本批各运行一次 `python3 scripts/check-release-readiness.py`，两次均为 `PASS=3 WARN=1 FAIL=1`，退出码 `1`。本批三套权限配置均通过五键检查，清单可解析，18 个图标条目尺寸匹配。WARN 为三套 plist 的 Xcode 版本变量尚未展开。FAIL 为两次都命中的八处既有疑似凭据文件，涉及测试夹具和管理端开发登录配置。扫描命中仍需发布负责人处置。Linux 环境未执行 Xcode 构建、模拟器、签名归档、真机或 App Store Connect 验证。

## Human release items

These checks do not establish release readiness by themselves. The release owner still needs to complete at least:

- a real-device smoke test, including camera, microphone, location, local-network discovery, recording, export, and upgrade behavior;
- App Store screenshots and metadata for every required device/language, with accurate feature claims;
- App Review notes, demo-account details where applicable, privacy answers, export-compliance answers, and any region-specific disclosures;
- archive/signing, TestFlight processing, crash-free validation, and final App Store Connect submission review.

The script does not build or archive the app, inspect the signed archive, contact App Store Connect, validate runtime permission behavior, verify screenshots, or decide whether Kwils is ready to submit. A passing run is only a mechanical preflight signal, not an approval to ship.
