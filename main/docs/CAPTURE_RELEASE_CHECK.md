# Capture Release Check

Date: 2026-06-20

## Done
- `RecordView` saves recordings through `AppStore`.
- Saved recordings bridge into `MediaStore`.
- Live markers are preserved as `RecordingMarker` and `MediaMarker`.
- Release pipeline auto-enqueues quality, court, local highlight, rally, and reel jobs.
- Saved camera recording opens review after the generation overlay.
- Imported videos open review after save.
- Real-device build, install, launch, and XCTest passed on physical device `Kwils`.

## Mock
- Simulator cannot provide full real camera acceptance.
- Cloud jobs may remain queued/failed until upload/cloud config exists.

## Beta
- AI framing and court lock are on-device assist surfaces.
- Cloud rally/reel tasks are Beta.

## Real API-ready
- Saved media state can be synced to backend media sync.
- AppStore upload and AI highlight paths remain intact.

## Blocked
- Human-operated physical iPhone camera/mic QA.
- Production OSS/storage activation.

## P0
- On unlocked physical iPhone, manually test grant camera/mic, deny camera/mic, record, pause, resume, marker, finish, save, review open.

## P1
- Test network offline/online replay queue on device with production storage enabled.

## P2
- Add UI automation where camera can be mocked safely.

## Next Version
- Hardware capture device integration.
