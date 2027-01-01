#!/usr/bin/env python3
"""Static preflight for the app privacy manifest and permission descriptions.

This intentionally checks only facts that are visible in this repository. It is
not a substitute for Xcode's generated privacy report or App Store Connect.
"""

from __future__ import annotations

import plistlib
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SUPPORT = ROOT / "Kwils" / "Support"
PROJECT = ROOT / "Kwils.xcodeproj" / "project.pbxproj"
MANIFEST = SUPPORT / "PrivacyInfo.xcprivacy"
PLISTS = [SUPPORT / f"Info-{name}.plist" for name in ("Debug", "Release", "Staging")]


def fail(message: str) -> None:
    raise SystemExit(f"privacy preflight failed: {message}")


def load(path: Path) -> dict:
    if not path.is_file():
        fail(f"missing {path.relative_to(ROOT)}")
    with path.open("rb") as handle:
        value = plistlib.load(handle)
    if not isinstance(value, dict):
        fail(f"{path.name} must contain a dictionary")
    return value


def require(condition: bool, message: str) -> None:
    if not condition:
        fail(message)


def main() -> int:
    manifest = load(MANIFEST)
    require(
        "PrivacyInfo.xcprivacy in Resources" in PROJECT.read_text(encoding="utf-8"),
        "PrivacyInfo.xcprivacy is not registered in the app Resources build phase",
    )
    require(manifest.get("NSPrivacyTracking") is False, "tracking must be false")

    collected = manifest.get("NSPrivacyCollectedDataTypes")
    require(isinstance(collected, list), "NSPrivacyCollectedDataTypes must be an array")
    collected_by_type = {item.get("NSPrivacyCollectedDataType"): item for item in collected}
    expected_types = {
        "NSPrivacyCollectedDataTypeUserID",
        "NSPrivacyCollectedDataTypeName",
        "NSPrivacyCollectedDataTypePhotosorVideos",
        "NSPrivacyCollectedDataTypeAudioData",
        "NSPrivacyCollectedDataTypeOtherUserContent",
        "NSPrivacyCollectedDataTypeProductInteraction",
    }
    require(set(collected_by_type) == expected_types, "collected data declarations changed; re-audit code and product behavior")
    for data_type, item in collected_by_type.items():
        require(item.get("NSPrivacyCollectedDataTypeLinked") is True, f"{data_type} linked flag must be true")
        require(item.get("NSPrivacyCollectedDataTypeTracking") is False, f"{data_type} tracking flag must be false")
        require(
            item.get("NSPrivacyCollectedDataTypePurposes") == ["NSPrivacyCollectedDataTypePurposeAppFunctionality"]
            or (
                data_type == "NSPrivacyCollectedDataTypeProductInteraction"
                and item.get("NSPrivacyCollectedDataTypePurposes") == ["NSPrivacyCollectedDataTypePurposeAnalytics"]
            ),
            f"unexpected purpose for {data_type}",
        )

    accessed = manifest.get("NSPrivacyAccessedAPITypes")
    require(isinstance(accessed, list), "NSPrivacyAccessedAPITypes must be an array")
    reasons = {
        item.get("NSPrivacyAccessedAPIType"): set(item.get("NSPrivacyAccessedAPITypeReasons", []))
        for item in accessed
    }
    require(
        reasons == {
            "NSPrivacyAccessedAPICategoryUserDefaults": {"CA92.1"},
            "NSPrivacyAccessedAPICategoryFileTimestamp": {"C617.1"},
            "NSPrivacyAccessedAPICategoryDiskSpace": {"E174.1", "85F4.1"},
            "NSPrivacyAccessedAPICategorySystemBootTime": {"35F9.1"},
        },
        "required-reason API declarations do not match the audited app usage",
    )

    source_files = list((ROOT / "Kwils").rglob("*.swift"))
    source = "\n".join(path.read_text(encoding="utf-8") for path in source_files)
    for marker, explanation in {
        "UserDefaults": "UserDefaults",
        "attributesOfItem": "file metadata/size",
        "volumeAvailableCapacityForImportantUsageKey": "disk space",
        "systemUptime": "system boot time",
        "TelemetryClient": "consent-gated product telemetry",
        "AVCaptureDevice.requestAccess": "camera/microphone capture",
        "PhotosPicker": "user-selected photo/video import",
    }.items():
        require(marker in source, f"manifest evidence missing for {explanation}: {marker}")

    for path in PLISTS:
        info = load(path)
        for key in (
            "NSCameraUsageDescription",
            "NSMicrophoneUsageDescription",
            "NSLocationWhenInUseUsageDescription",
            "NSLocalNetworkUsageDescription",
            "NSPhotoLibraryAddUsageDescription",
        ):
            value = info.get(key)
            require(isinstance(value, str) and len(value.strip()) >= 12, f"{path.name} missing specific {key}")
        require("相机" in info["NSCameraUsageDescription"], f"{path.name} camera text is not Chinese/specific")
        require("麦克风" in info["NSMicrophoneUsageDescription"], f"{path.name} microphone text is not Chinese/specific")
        require("位置" in info["NSLocationWhenInUseUsageDescription"], f"{path.name} location text is not Chinese/specific")
        require("局域网" in info["NSLocalNetworkUsageDescription"], f"{path.name} local-network text is not Chinese/specific")
        require("相册" in info["NSPhotoLibraryAddUsageDescription"], f"{path.name} photo text is not Chinese/specific")

    sys.stdout.write("privacy preflight passed: manifest, required-reason APIs, permissions, and target registration\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
