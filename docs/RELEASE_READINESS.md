# Release readiness checks

Run the dependency-free, read-only check from the repository root before preparing an iOS release:

```bash
python3 scripts/check-release-readiness.py
```

The script reports `PASS`, `WARN`, or `FAIL` for five mechanical checks:

- all three iOS `Info.plist` configurations contain the required camera, microphone, location, photo-library, and local-network usage-description keys;
- `PrivacyInfo.xcprivacy` exists and parses as a plist dictionary;
- every AppIcon entry in `Contents.json` has a file with the declared PNG pixel dimensions;
- `CFBundleShortVersionString` and `CFBundleVersion` use numeric version formats (unexpanded Xcode build variables are reported as `WARN`);
- repository text files do not contain the configured private-key, token, or credential-assignment patterns. Suspected matches are reported by file path only, never by value.

The process exits non-zero when any check is `FAIL`; warnings do not change the exit status. The secret scan is heuristic and cannot prove that a repository is free of credentials. It does not inspect binary media and it is not a substitute for secret scanning, code review, or App Store Connect checks.

## Human release items

These checks do not establish release readiness by themselves. The release owner still needs to complete at least:

- a real-device smoke test, including camera, microphone, location, local-network discovery, recording, export, and upgrade behavior;
- App Store screenshots and metadata for every required device/language, with accurate feature claims;
- App Review notes, demo-account details where applicable, privacy answers, export-compliance answers, and any region-specific disclosures;
- archive/signing, TestFlight processing, crash-free validation, and final App Store Connect submission review.

The script does not build or archive the app, inspect the signed archive, contact App Store Connect, validate runtime permission behavior, verify screenshots, or decide whether Kwils is ready to submit. A passing run is only a mechanical preflight signal, not an approval to ship.
