# Kwils 换机交接

1. 在新 Mac 登录有权访问此私有仓库的 GitHub 账号，克隆仓库。使用 ZIP 时，解压后打开 `Kwils-Migration` 文件夹。
2. 在 Codex 的 Projects 添加仓库根目录，选择 This computer，新建一个本地聊天。
3. 将下面这段话发送给 Codex。

> 请读取项目根目录的 AGENTS.md，按换机交接建立五个聊天。我授权你在当前 Kwils 项目中创建或复用五个独立的本地 Codex 聊天，标题分别为「Kwils · 今日」「Kwils · 社区」「Kwils · 录像」「Kwils · Arena」「Kwils · 我的」。把共享交接上下文和对应模块任务写入每个聊天的首条指令，核对每个聊天都已创建或复用，发我五个聊天的结果。先只读识别工程和模块，等我指定下一项开发任务。

主 iOS 工程位于 `main/ios/KwilsApp/Kwils.xcodeproj`。用 Xcode 打开，选择 `Kwils` scheme 和 iPhone 模拟器运行。社区快照位于 `kwils-community/`。
