# Kwils Edge Gateway

Local reference service for professional capture. It implements the versioned LAN contract consumed by the Kwils iOS app. The included adapter is explicitly simulated; it is not an industrial-camera or DJI integration.

## Quick start

```bash
npm install
npm run dev
```

The development command generates a six-second test video with `ffmpeg`, starts the HTTP gateway on port `9480`, and advertises `_kwils-capture._tcp` over Bonjour/mDNS. The pairing code is generated locally in `var/pairing-code.txt` with owner-only permissions and is never printed by the service.

Open `var/pairing-code.txt` locally, then enter that code in the Kwils iOS professional capture panel. Both devices must be on the same LAN and multicast DNS must be allowed.

## Environment

- `KWILS_GATEWAY_PUBLIC_HOST`: LAN IP advertised to iOS; inferred when omitted.
- `KWILS_GATEWAY_PORT`: HTTP port, default `9480`.
- `KWILS_GATEWAY_NAME`: Bonjour display name.
- `KWILS_GATEWAY_PAIRING_CODE`: optional operator-supplied pairing code; do not commit it.
- `KWILS_GATEWAY_PAIRING_REQUIRED=false`: local development only.
- `KWILS_GATEWAY_SAMPLE_VIDEO`: playable MP4 used by the simulated adapter.
- `KWILS_GATEWAY_RECORDINGS_DIR`: finalized recording directory.

## Hardware adapter boundary

Implement `CameraAdapter` in `src/contracts.ts` for an approved industrial camera or DJI SDK. The protocol, authentication, signed preview/file URLs, recording state machine, and iOS integration remain unchanged.

Current reference limitations: tokens and sessions are memory-only across gateway restart; pairing revocation/rotation, TLS certificate provisioning, true camera timecode, multi-camera synchronization, and hardware interruption recovery still require production work.
