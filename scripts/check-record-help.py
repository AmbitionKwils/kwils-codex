"""Check the offline Today T52 route and guidance without an iOS runtime."""
import re
from pathlib import Path

app = Path(__file__).resolve().parents[1] / "main/ios/KwilsApp"
features = app / "Kwils/Features"
home = (features / "ReferenceHomeView.swift").read_text()
guide = (features / "RecordingHelpView.swift").read_text()
project = (app / "Kwils.xcodeproj/project.pbxproj").read_text()

assert re.search(r'title:\s*"录制帮助"[^)]*action:\s*\{\s*showRecordingHelp = true\s*\}', home)
assert re.search(r'\.sheet\(isPresented: \$showRecordingHelp\)\s*\{\s*NavigationStack\s*\{\s*RecordingHelpView\(\)', home)
assert "帮助页即将开放" not in home
for phrase in (
    "相机权限", "系统设置", "麦克风未授权", "无声录像", "横屏", "底线后方",
    "双打边线", "本地保存完成", "本地回放", "待处理的中断录像", "保留可用分段",
    "可能不完整", "丢弃恢复记录", "原始文件仍保留在本机",
):
    assert phrase in guide, phrase

assert "path = RecordingHelpView.swift;" in project
assert project.count("RecordingHelpView.swift in Sources") == 2
