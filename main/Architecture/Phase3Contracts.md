# Kwils Phase 3 Shared Contracts

## Scope

This gate freezes cross-module transport contracts before Phase 3 product work. It does not migrate existing UI or replace Phase 2 persistence models. All new contracts are `Codable`, `Sendable`, and value-semantic so they can cross repositories, actors, persistence, and network boundaries.

## Phase 2 reality

Kwils iOS is currently one application target rather than separate Swift modules. Directory boundaries are therefore ownership rules enforced by review, not compiler-enforced module imports.

| Domain | Current source of truth |
| --- | --- |
| Recording lifecycle | `Media/MediaDomain.swift`: `RecordingSession`, `RecordingSessionState` |
| Crash-safe file manifest | `Core/Capture/RecordingSessionManager.swift`: `RecordingSessionManifest`, `RecordingSegmentManifest` |
| Local media asset | `Media/MediaDomain.swift`: `RecordingAsset`, `DerivedMediaAsset`, `MediaSegment` |
| Camera discovery and state | `Core/Device/CameraDeviceInfrastructure.swift`: `CameraSource`, `CameraSourceState`, `RemoteDeviceStatus` |
| Upload, AI, export work | `Media/MediaDomain.swift`: `UploadTask`, `AIJob`, `ExportTask` |
| Community | `Core/Models.swift`: `Post`; `Features/ReferenceCommunityView.swift`: repository and feed orchestration |
| Arena | `Features/ReferenceArenaView.swift`: `ArenaVenue`, `ArenaMatch`, repository and queries |
| Account/Profile | `Core/Backend`: `AuthState`, `ProfileRepository`, `MediaRepository`, `AppEntitlement`; remote DTOs live in `Core/NetworkModels.swift` |

The names `MediaAsset`, `RecordingSegment`, `DeviceState`, `Match`, `Profile`, and `Entitlement` do not currently identify canonical public structs. Do not create aliases with those names merely to satisfy naming symmetry. Use the source-of-truth types above until an explicit migration is approved.

## Duplicate and overlapping models

These overlaps are retained for compatibility in this gate:

| Overlap | Decision |
| --- | --- |
| `Recording` vs `RecordingSession` vs `RecordingSessionManifest` | `RecordingSession` is the domain lifecycle; manifest is crash recovery; `Recording` is legacy AppStore compatibility. Do not add another session model. |
| `RecordingMarker` vs `MediaMarker` | New capture/AI events use `SessionEvent`; adapters may project events into `MediaMarker`. Existing types remain unchanged. |
| `AIAnalysisTask` vs `AIJob` | `AIJob` remains the Phase 2 media task. New cross-pipeline status uses `ProcessingJob`; adapters map rather than duplicate execution. |
| `CommunityPost` vs `Post` | `Post` is the Community domain contract. `CommunityPost` remains a legacy/backend compatibility DTO. |
| `Venue` vs `ArenaVenue` | `ArenaVenue` is the Arena feature model; legacy `Venue` remains in `AppSnapshot`. `CaptureContext` carries only IDs across modules. |
| `CameraSlot` vs `CameraSource` | `CameraSource` is device identity; `CameraSlot` is Record UI/runtime placement. |
| `AthleteProfile` vs `RemoteProfile` vs Profile snapshots | Remote DTO, legacy snapshot, and UI projection have different roles. Account repositories remain owner. |
| `MediaRoute`, `ProfileRoute`, `AppTab` | Existing local routes remain. `AppRoute` is the new cross-module route contract and is not wired into UI in this gate. |

## Contract ownership

| Contract | Owner | Consumers |
| --- | --- | --- |
| `SessionEvent`, `SessionTimelineTimestamp` | Record/Capture Domain | Analysis, Media, Today summaries |
| `SessionAnalysis`, `AnalysisStatus` | Analysis | Today, Community highlights, Profile statistics |
| `ProcessingJob` | Core Media orchestration | Record handoff, Analysis, Media sync, Today summaries |
| `CaptureContext` | Core Capture | Today, Arena, Record routing/preflight |
| `CameraCapability`, `DeviceHealth` | Core Device | Record preflight, Today device summary |
| `AIModelRuntime`, provider protocols | Core Analysis | Record/Analysis adapters only |
| `FeatureFlag` | Application configuration | Route/preflight and feature composition |
| `AppRoute` | Application navigation contract | AppShell and feature entry points |

## Event timeline

`SessionEvent.timestamp` is `SessionTimelineTimestamp`: integer microseconds relative to the recording session origin. It is never a UI wall-clock `Date` and must not be produced from `Date()`.

Record owns event creation for recording lifecycle and device interruption events. AI providers may emit detections through Analysis, but must preserve the same session timeline. Device clock synchronization must translate remote device time into this timeline before events are persisted.

`startedAt` and `completedAt` on `SessionAnalysis` and `ProcessingJob` are process wall-clock dates. They are operational metadata, not match timeline coordinates.

## AI pipeline

```text
Record frame + SessionTimelineTimestamp
    -> PoseProvider / ShuttleDetectionProvider / ActionClassifierProvider
    -> SessionEvent candidates
    -> Analysis aggregation
    -> SessionAnalysis (partial is valid)
    -> Media highlight projection / Today summary / Profile statistics
```

Business and feature layers depend on provider protocols. `VNCoreMLRequest`, `MLModel`, Vision, Core ML, or a future Core AI API belong only in provider/runtime adapters. The existing Vision implementation in `CaptureService` is not migrated by this gate; future work should wrap it behind `VisionPoseProvider` and `CoreMLShuttleProvider` without making recording depend on AI success.

An AI failure may produce `AnalysisStatus.partial` when usable events or metrics already exist. It must not fail capture, local persistence, or playback.

## Processing jobs

`ProcessingJob` is the cross-pipeline status envelope for AI analysis, export, thumbnail generation, HLS processing, and upload. It does not replace `AIJob`, `ExportTask`, or `UploadTask` execution state in Phase 2. Repositories must map their domain jobs to this envelope at module boundaries.

## CaptureContext

Today and Arena may construct a `CaptureContext` and request `AppRoute.record(context:)`. Only Record may run preflight and create or control the capture session.

```text
Today or Arena
    -> CaptureContext
    -> AppRoute.record
    -> Record Preflight
    -> CaptureCoordinator
    -> CaptureEngine / DeviceManager
```

Community, Profile, and Analysis must never call `CaptureEngine` or `AVCaptureSession`.

## Feature flags

Every Phase 3 high-risk capability has an independent `FeatureFlag`. `FeatureFlagConfiguration.releaseDefault` enables none of them. Shipping code is not permission to enable a flag; release configuration must opt in to each capability after validation.

Flags are gates, not entitlement or authorization checks. A feature may require all three: feature flag, entitlement, and runtime/preflight readiness.

## Dependency direction

```text
AppShell / composition root
    -> Features (Today, Community, Record, Arena, Profile)
    -> Core contracts

Features
    -> ViewModel / Service / Repository
    -> Core contracts

Record -> Capture + Device -> SessionEvent
Analysis -> AI provider protocols + SessionEvent -> SessionAnalysis
Media -> RecordingSession / RecordingAsset + ProcessingJob
Today -> summaries only
Community -> Post + Media/Highlight projections only
Arena -> Arena domain + CaptureContext only
Profile -> Account + long-term asset/statistics projections only

Infrastructure adapters -> Backend / Vision / Core ML / AVFoundation / persistence
```

## Forbidden dependencies

- Today or Arena directly controlling `CaptureEngine`, `CaptureCoordinator`, or `AVCaptureSession`.
- Community importing or invoking capture infrastructure.
- Today running pose, shuttle, or action models.
- Profile calculating `SessionAnalysis` from raw events.
- AI provider failure changing a successfully recorded local session into a capture failure.
- Network or cloud failure blocking local recording finalization.
- Feature modules defining new timestamps for the same session timeline.
- Enabling all Phase 3 flags automatically in Release builds.

## Adoption rules for module owners

- Record emits `SessionEvent` and remains capture source of truth.
- Analysis consumes session-timeline inputs and owns `SessionAnalysis`.
- Today consumes repository summaries; it does not execute Analysis.
- Community consumes `RecordingAsset`/highlight projections and creates `Post`; it does not own analysis or capture.
- Arena creates `CaptureContext` with venue, court, match, or booking IDs and routes to Record.
- Profile consumes persisted long-term statistics and assets; it does not derive raw session analysis.
- Existing models are mapped at repository boundaries. No module may introduce a second `RecordingSession`, `Post`, `UploadTask`, `CameraSource`, or entitlement model.
