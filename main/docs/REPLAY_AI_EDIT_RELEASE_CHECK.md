# Replay / AI Edit Release Check

Date: 2026-06-20

## Done
- Media workbench lists bridged recordings and media assets.
- Asset detail offers play, edit, one-tap AI queue, upload, draft save, and export/share.
- AI progress/result/failure states are visible in asset detail.
- Retry and cancel are exposed for relevant AI job states.
- Highlight timeline shows manual markers and AI highlight candidates.
- Rally timeline shows segments or a clear queued/empty state.
- Template/highlight-type controls are visible.
- Cloud and multi-angle capabilities are labeled Beta.
- Replay pipeline unit coverage passes on simulator and physical device.

## Mock
- AI suggestions may be locally generated or seeded until real cloud jobs finish.

## Beta
- Rally segmentation.
- Reel generation.
- Multi-angle reconstruction.
- Player detail.

## Real API-ready
- Job queue and sync objects already carry provider, state, progress, error, and retry metadata.

## Blocked
- Uploaded remote video IDs with production storage enabled.
- Human-operated Capture-save-to-Replay smoke.

## P0
- Replay open after physical camera Capture save must be verified manually on real device.

## P1
- Validate failed cloud job retry after upload completes.

## P2
- More advanced timeline editing presets.

## Next Version
- Full social publishing from exported clips.
