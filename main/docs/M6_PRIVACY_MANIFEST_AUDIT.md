# M6 隐私清单与权限说明核查

基线：`2675d81`。核查范围是主 iOS App `Kwils` target、三套 `Info-*.plist`、`PrivacyInfo.xcprivacy`、Swift 源码中的系统 API 使用和工程依赖；不包含 `kwils-community/`。

## 1. 价值

保证上架包包含 Apple 要求的隐私清单，且用户在授权相机、麦克风、定位、局域网和导出到相册时能看到具体中文用途，降低隐私清单缺失或权限文案不清导致的审核风险。

## 2. 范围

- `PrivacyInfo.xcprivacy` 已登记到 `Kwils` target 的 Resources build phase。
- 清单声明与实际使用一致：仅应用内 `UserDefaults`（CA92.1）、应用容器文件元数据/大小（C617.1）、磁盘空间（E174.1、85F4.1）和应用内计时（35F9.1）。
- 数据声明覆盖登录身份/姓名、用户主动选择或生成的照片视频/音频/其他内容，以及用户同意后发送的产品交互遥测；不声明 tracking，且无第三方 SDK 或 Swift Package 依赖。
- Debug、Release、Staging 三套 plist 均提供相机、麦克风、定位、局域网和仅添加相册权限用途说明；未添加不需要的完整相册读取权限。

## 3. 验收

运行 `python3 main/ios/KwilsApp/scripts/check-privacy-manifest.py` 应通过。脚本会校验 plist/XML 结构、四类 required-reason API 及 reason code、六类数据声明、源码证据、三套权限文案和工程资源登记。

## 4. 测试

已执行静态隐私预检并通过；已用 Apple 官方 Privacy Manifest 文档核对声明字段和 required-reason reason code。未执行 iOS Simulator/Xcode 构建或 XCTest，因为本任务只涉及 plist、manifest 和静态审计脚本。

## 5. 未真机

未进行真机授权弹窗、相机/麦克风拒绝后无声录像、局域网发现、定位拒绝后手动城市和系统相册导出验证；这些仍需在有签名与设备的 release candidate 验收中完成。

## 6. 风险

App Store Connect/Xcode 可能随 SDK 更新增加新的 required-reason API；第三方 SDK 若未来引入，必须保留其自带 PrivacyInfo.xcprivacy 并重新核对营养标签。当前产品分析遥测由用户同意控制，若服务端或产品策略改变数据用途，必须同步更新清单与隐私政策。

## 7. 回滚

回滚本次提交即可恢复原有 manifest/plist 与脚本状态；回滚后必须重新运行静态预检，并不得以删除 `PrivacyInfo.xcprivacy` 或权限用途字符串作为解决方案。
