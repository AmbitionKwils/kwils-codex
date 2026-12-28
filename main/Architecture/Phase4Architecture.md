# Kwils Phase 4 Architecture

Status: contract freeze. This document does not claim that production Edge hardware, cloud processing, HLS delivery, Auto Director, fleet telemetry, or TestFlight release automation are implemented.

## Current Architecture

- iOS is a SwiftUI application with one app target. `AppShell` owns the five top-level areas; features consume shared contracts under `Core`.
- `RecordingSession` and `RecordingAsset` in `Media/MediaDomain.swift` remain the recording and media source of truth. Phase 4 exposes `MediaAsset` as a type alias, not a second persisted model.
- Record owns capture, local recording, segments, device access, and preflight. Analysis consumes session events and media. Community consumes publishable media references. Arena creates `CaptureContext`. Today and Profile consume summaries.
- The TypeScript Edge Gateway implements discovery, pairing, protocol-header checks, preview URLs, and recording control around a simulated adapter. It is not yet a production Kwils Edge hardware driver.
- The Express/TypeScript server uses local persistence and optional object storage integrations. Environment and cloud media processing isolation are not yet enforced end to end.

## Dependency Direction

```text
AppShell -> Features -> Core contracts

Today/Profile -> Session/Analysis/Media summaries
Arena -> CaptureContext -> Record preflight
Community -> MediaRendition/communityPlayback
Record -> Capture/Device -> RecordingSession/RecordingSegment/SessionEvent
Analysis -> SessionEvent/MediaAsset -> SessionAnalysis/Highlight/DirectorTimeline
Media processors -> MediaAsset -> MediaRendition
iOS Device client -> Edge Gateway -> hardware adapter
Server workers -> MediaProcessingJob -> storage/CDN
```

Forbidden dependencies:

- Today, Arena, Community, and Profile must not access `AVCaptureSession`, `CaptureEngine`, or device transport directly.
- Auto Director and AI providers must not import or control Capture UI.
- Community must not create an alternative video/session model.
- UI code must not calculate cross-camera timestamps or processing idempotency keys ad hoc.

## Model Ownership

| Contract | Owner | Consumers |
| --- | --- | --- |
| `RecordingSession`, `RecordingSegment`, `RecordingAsset` / `MediaAsset` | Core Media + Record | Analysis, Today, Community, Profile |
| `MediaRendition`, `MediaVariant` | Core Media | Record, Community, Profile, cloud workers |
| `ProcessingJob` | Core Media shared job envelope | Today, Profile, activity surfaces |
| `MediaProcessingJob` | Core Media pipeline | media workers, upload/export clients |
| `SessionTime`, `SessionEvent` | Core Capture/Domain | Record, Device, Analysis, Director |
| `KwilsDeviceProtocolVersion`, `DeviceCapabilities`, `DeviceHandshake` | Core Device | Record and Edge clients |
| `DirectorDecision`, `DirectorTimeline` | Core Analysis | media renderer, review surfaces |
| `PerformanceBudget`, `PerformanceReport` | Core Domain | capture, device, AI, media, release gate |
| `RuntimeEnvironmentConfiguration` | Core Backend | app bootstrap and service composition |
| `TelemetryEvent`, `AppLogger` | Core Domain | operational module boundaries |

Legacy names such as `CloudVideo` and `CommunityMediaReference` are presentation or transport adapters only. They must map to canonical asset IDs and renditions; they must not become independent persistence sources.

## Media Pipeline

`MediaAsset` identifies the logical recording asset. Every derivative is a `MediaRendition` with a canonical variant:

- `original`
- `proxy`
- `thumbnail`
- `poster`
- `highlight`
- `communityPlayback`
- `export`

`MediaRendition` records codec, container, dimensions, frame rate, bitrate, duration, remote path, optional local path, lifecycle status, and creation time. Community HLS playback must resolve a `communityPlayback` rendition rather than store a separate feed-video object.

The pipeline is:

```text
RecordingAsset -> MediaProcessingJob -> processor -> MediaRendition -> storage/CDN
```

Each `MediaProcessingJob` has an idempotency key derived from job type, input asset, output specification, and processor version. Retrying preserves the job identity, idempotency key, and reserved output asset ID. Persistence must enforce uniqueness on the idempotency key before a worker is production-ready.

## Device Protocol

Connection order is fixed:

```text
discovered -> protocol negotiated -> capabilities received -> authenticated -> ready
```

Compatibility is based on structured `major.minor` protocol versions. A major-version mismatch is incompatible; minor versions can negotiate only through declared capabilities. Firmware strings are informational and must never select behavior.

Required capabilities are typed: recording, preview, clock sync, multi-camera, remote settings, and health telemetry. A device or simulator must advertise only implemented capabilities. Authentication occurs after protocol and capability negotiation and before access to protected capture operations.

## Master Timeline

`SessionTime` is the canonical signed microsecond offset from the start of the master session timeline. It is not wall-clock `Date`, raw remote milliseconds, or an arbitrary `CMTime`.

- `SessionClockMapping` maps a named remote clock into master session time.
- `SessionTimeConverter` converts explicit wall-clock and media presentation origins.
- `RecordingSegment`, `SessionEvent`, highlights, camera-frame metadata, AI observations, and director decisions must persist master-timeline timestamps.
- Wall-clock dates remain allowed for audit/lifecycle fields such as `createdAt`; they cannot be used for cross-camera alignment.

Clock offset and jitter must be measured and persisted with performance reports. Unmapped or invalid clocks are explicit errors, never silently replaced with `Date()`.

## Auto Director

`AutoDirector` consumes only court calibration, tracked player state, tracked shuttle state, and camera source state at a `SessionTime`. It outputs a `DirectorDecision` with source camera, optional normalized crop, reason, confidence, and transition (`cut`, `smoothCrop`, or `hold`). Ordered decisions form a versioned `DirectorTimeline`.

Auto Director does not control capture UI and must be independently disabled by feature flag. Its decisions are analysis output and must not jeopardize the original recordings.

## Performance Contract

`PerformanceReport` records capture FPS, recording dropped frames, AI inference FPS and latency, preview latency, remote clock offset and jitter, CPU, memory, thermal state, and upload throughput. Budgets are optional measured thresholds identified by version; Phase 4 intentionally defines no unmeasured default numbers.

Any recording frame drop attributed to AI is a P0 regression. Capture continues when AI is degraded or disabled. Release qualification requires device-specific reports under representative thermal, storage, network, and multi-camera conditions.

## Environment Strategy

Development, Staging, and Production must have distinct API bases, database namespaces, object-storage namespaces, and feature-flag namespaces. Production APIs require HTTPS. Bootstrap must reject duplicate environment resources rather than silently sharing them.

- Development can use simulators and seeded data.
- Staging is the only environment for end-to-end Edge, cloud processing, and TestFlight beta validation.
- Production accepts only production identities and production storage paths.
- Secrets, signing material, access tokens, and storage credentials come from secure runtime or CI configuration and never from source control.

The contract validates configuration shape. Server deployment, database credentials, buckets, queues, and CDN separation still require infrastructure enforcement before release.

## Logging And Observability

`AppLogger` defines fixed categories: capture, device, AI, media, network, community, arena, and account. Log event names are machine-readable and non-sensitive; structured context accepts typed IDs and safe error codes only. Tokens, passwords, authorization headers, cookies, pairing codes, and private media URLs are forbidden.

`TelemetryEvent` is a versioned operational contract for capture, device, analysis, upload, publish, and Arena-to-capture lifecycle events. It is not a blanket click tracker. Existing Community interaction analytics remain a separate consent and product-analytics concern.

Existing direct logging must be migrated incrementally when its owning module is changed. Contract creation alone does not prove that every legacy log call is sanitized or that a telemetry backend exists.

## Security Boundary

- Pairing and authentication guard device control and private media URLs.
- Signed media URLs are transport details and cannot be persisted in logs or telemetry.
- Original recordings remain usable when AI, cloud processing, upload, or telemetry fails.
- Environment identity must accompany telemetry and processing jobs so staging data cannot be interpreted as production.
- Feature flags are deny-by-default for new Phase 4 capabilities in Release builds.

## Module Ownership

- Record owns capture, segments, Edge connection, timeline anchoring, and raw performance collection.
- Analysis owns AI runtimes, observations, highlights, Auto Director, and analysis versions.
- Core Media owns assets, renditions, processing job contracts, exports, and playback transport metadata.
- Community consumes `communityPlayback` renditions and publish state; it cannot run capture or transcode video in UI code.
- Arena creates `CaptureContext` and reservations; it cannot access device or camera APIs.
- Today consumes summaries and important processing state; it cannot load AI models or camera sessions.
- Profile consumes long-lived assets, entitlements, and fleet summaries; it cannot calculate analysis.
- Backend/Edge owners implement workers, hardware adapters, isolation, persistence uniqueness, and operational sinks behind these contracts.

## Feature Flags

Phase 4 flags include Auto Director, media renditions, HLS community playback, cloud processing, device fleet health, and production observability. Release defaults remain disabled until the owning implementation and release-gate evidence are complete. Source code presence never enables a capability by itself.

## TestFlight Beta Release Gate

A beta candidate is not ready until evidence exists for all applicable gates:

1. Clean Release build and contract/unit suites pass with non-zero executed tests.
2. Critical navigation and local-record UI smoke tests pass.
3. Physical-device capture, interruption recovery, storage exhaustion, and backgrounding are verified.
4. Multi-camera clock offset/jitter and synchronized playback are measured against approved budgets.
5. AI-on capture proves zero AI-induced recording dropped frames.
6. Staging Edge handshake, authentication, media upload, processing idempotency, and HLS playback pass end to end.
7. Production environment isolation, privacy manifests, logging redaction, feature-flag defaults, and rollback are reviewed.
8. Signed archive and TestFlight upload validation complete without exposing credentials.

CI automation for this complete gate does not yet exist; it is Phase 4 implementation work, not satisfied by this contract freeze.

## Known Phase 4 Debt And Risk

- Edge hardware access is simulated; device protocol authentication and fleet health have no production adapter.
- Existing remote clock synchronization is a base implementation, not a measured strict multi-camera playback guarantee.
- Existing derived media metadata and job persistence do not yet enforce rendition uniqueness or idempotency at the database layer.
- HLS transcode, cloud workers, CDN delivery, Auto Director runtime, and fleet telemetry are not implemented end to end.
- Environment separation is incomplete outside the new client configuration contract.
- Existing module loggers and server/Edge logs have not all migrated to the Phase 4 safe logging boundary.
- There is no production telemetry sink or full TestFlight CI gate.
- The highest risks are timestamp drift, duplicate outputs on retry, AI-caused capture regression, cross-environment data contamination, and sensitive metadata leakage.
