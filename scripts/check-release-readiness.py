#!/usr/bin/env python3
"""Read-only, dependency-free checks for the Kwils iOS release inputs."""

from __future__ import annotations

import argparse
import json
import plistlib
import re
import struct
import sys
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Check:
    name: str
    status: str
    detail: str


class ReleaseReadiness:
    REQUIRED_PERMISSION_KEYS = (
        "NSCameraUsageDescription",
        "NSMicrophoneUsageDescription",
        "NSLocationWhenInUseUsageDescription",
        "NSPhotoLibraryAddUsageDescription",
        "NSPhotoLibraryUsageDescription",
        "NSLocalNetworkUsageDescription",
    )
    INFO_PLISTS = (
        Path("main/ios/KwilsApp/Kwils/Support/Info-Debug.plist"),
        Path("main/ios/KwilsApp/Kwils/Support/Info-Release.plist"),
        Path("main/ios/KwilsApp/Kwils/Support/Info-Staging.plist"),
    )
    PRIVACY_MANIFEST = Path("main/ios/KwilsApp/Kwils/Support/PrivacyInfo.xcprivacy")
    APP_ICON = Path("main/ios/KwilsApp/Kwils/Assets.xcassets/AppIcon.appiconset")

    # These patterns intentionally identify common credential shapes, not values.
    SECRET_PATTERNS = (
        re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----"),
        re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
        re.compile(r"\b(?:ghp|github_pat|xox[baprs])-[-A-Za-z0-9_]{12,}\b"),
        re.compile(
            r"(?i)\b(?:api[_-]?key|secret|password|token)\s*[:=]\s*['\"](?!\$\{[^}]+\}|\$[A-Z_][A-Z0-9_]*\b)[^'\"]{12,}['\"]"
        ),
    )
    SECRET_EXCLUDE_DIRS = {".git", "node_modules", "DerivedData", "build", ".build"}
    BINARY_SUFFIXES = {
        ".png", ".jpg", ".jpeg", ".gif", ".heic", ".mp4", ".mov", ".m4v", ".pdf", ".zip", ".xcuserstate"
    }

    def __init__(self, root: Path) -> None:
        self.root = root.resolve()
        self.checks: list[Check] = []

    def add(self, name: str, status: str, detail: str) -> None:
        self.checks.append(Check(name, status, detail))

    def check_permissions(self) -> None:
        missing_files = []
        missing = {}
        invalid = []
        for relative_path in self.INFO_PLISTS:
            path = self.root / relative_path
            if not path.is_file():
                missing_files.append(str(relative_path))
                continue
            try:
                with path.open("rb") as handle:
                    data = plistlib.load(handle)
            except (OSError, plistlib.InvalidFileException, ValueError) as exc:
                invalid.append(f"{relative_path} ({type(exc).__name__})")
                continue
            absent = [key for key in self.REQUIRED_PERMISSION_KEYS if not str(data.get(key, "")).strip()]
            if absent:
                missing[str(relative_path)] = absent
        if missing_files or missing or invalid:
            details = []
            if missing_files:
                details.append("missing files: " + ", ".join(missing_files))
            if invalid:
                details.append("unreadable plist: " + ", ".join(invalid))
            for path, keys in missing.items():
                details.append(f"{path}: missing {', '.join(keys)}")
            self.add("Privacy permission usage descriptions", "FAIL", "; ".join(details))
        else:
            self.add(
                "Privacy permission usage descriptions",
                "PASS",
                f"{len(self.INFO_PLISTS)} Info.plist files contain all {len(self.REQUIRED_PERMISSION_KEYS)} required keys",
            )

    def check_privacy_manifest(self) -> None:
        path = self.root / self.PRIVACY_MANIFEST
        if not path.is_file():
            self.add("PrivacyInfo.xcprivacy", "FAIL", f"missing {self.PRIVACY_MANIFEST}")
            return
        try:
            with path.open("rb") as handle:
                data = plistlib.load(handle)
        except (OSError, plistlib.InvalidFileException, ValueError) as exc:
            self.add("PrivacyInfo.xcprivacy", "FAIL", f"not parseable ({type(exc).__name__})")
            return
        if not isinstance(data, dict):
            self.add("PrivacyInfo.xcprivacy", "FAIL", "root value is not a dictionary")
            return
        self.add("PrivacyInfo.xcprivacy", "PASS", "present and parseable as a plist dictionary")

    @staticmethod
    def png_dimensions(path: Path) -> tuple[int, int] | None:
        try:
            with path.open("rb") as handle:
                header = handle.read(24)
            if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
                return None
            return struct.unpack(">II", header[16:24])
        except (OSError, struct.error):
            return None

    def check_icons(self) -> None:
        directory = self.root / self.APP_ICON
        contents_path = directory / "Contents.json"
        if not contents_path.is_file():
            self.add("App icon set", "FAIL", f"missing {self.APP_ICON / 'Contents.json'}")
            return
        try:
            contents = json.loads(contents_path.read_text(encoding="utf-8"))
            images = contents["images"]
        except (OSError, json.JSONDecodeError, KeyError, TypeError):
            self.add("App icon set", "FAIL", "Contents.json is not valid icon metadata")
            return

        problems = []
        for image in images:
            filename = image.get("filename")
            if not filename or not (directory / filename).is_file():
                problems.append(f"missing {filename or '<filename>'}")
                continue
            declared = image.get("size", "")
            scale = image.get("scale", "1x")
            try:
                points = float(str(declared).split("x", 1)[0])
                multiplier = float(str(scale).removesuffix("x"))
                expected = (round(points * multiplier), round(points * multiplier))
            except ValueError:
                problems.append(f"invalid size metadata for {filename}")
                continue
            actual = self.png_dimensions(directory / filename)
            if actual != expected:
                problems.append(f"wrong dimensions for {filename}")
        if problems:
            self.add("App icon set", "FAIL", "; ".join(problems))
        else:
            self.add("App icon set", "PASS", f"{len(images)} metadata entries have matching PNG files and dimensions")

    def check_versions(self) -> None:
        unresolved = []
        invalid = []
        for relative_path in self.INFO_PLISTS:
            path = self.root / relative_path
            if not path.is_file():
                continue
            try:
                with path.open("rb") as handle:
                    data = plistlib.load(handle)
            except (OSError, plistlib.InvalidFileException, ValueError):
                continue
            short = str(data.get("CFBundleShortVersionString", "")).strip()
            build = str(data.get("CFBundleVersion", "")).strip()
            if "$(" in short or "$" in build:
                unresolved.append(str(relative_path))
                continue
            if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?", short) or not re.fullmatch(r"\d+(?:\.\d+)*", build):
                invalid.append(str(relative_path))
        if invalid:
            self.add("Version number format", "FAIL", "invalid version values in: " + ", ".join(invalid))
        elif unresolved:
            self.add("Version number format", "WARN", "Xcode version variables are unresolved in: " + ", ".join(unresolved))
        else:
            self.add("Version number format", "PASS", "marketing and build versions match numeric version formats")

    def check_secrets(self) -> None:
        matches: set[str] = set()
        for path in self.root.rglob("*"):
            if not path.is_file() or any(part in self.SECRET_EXCLUDE_DIRS for part in path.parts) or path.suffix.lower() in self.BINARY_SUFFIXES:
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError):
                continue
            if any(pattern.search(text) for pattern in self.SECRET_PATTERNS):
                matches.add(str(path.relative_to(self.root)))
        if matches:
            self.add("Suspected secret patterns", "FAIL", "review files: " + ", ".join(sorted(matches)))
        else:
            self.add("Suspected secret patterns", "PASS", "no configured credential patterns found")

    def run(self) -> int:
        self.check_permissions()
        self.check_privacy_manifest()
        self.check_icons()
        self.check_versions()
        self.check_secrets()
        for check in self.checks:
            print(f"{check.status:<4} {check.name}: {check.detail}")
        counts = {status: sum(check.status == status for check in self.checks) for status in ("PASS", "WARN", "FAIL")}
        print(f"SUMMARY PASS={counts['PASS']} WARN={counts['WARN']} FAIL={counts['FAIL']}")
        return 1 if counts["FAIL"] else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1], help="repository root")
    args = parser.parse_args()
    return ReleaseReadiness(args.root).run()


if __name__ == "__main__":
    sys.exit(main())
