---
name: kwils-hardware-control-skill
description: Use for Kwils hardware control work, including two-axis gimbal concepts, ESP32, pan/tilt control, mini program device-control pages, auto court finding, presets, safety states, and hardware secrecy.
---

# Kwils Hardware Control Skill

## Responsibilities

Handle Kwils smart badminton recording hardware planning and software integration.

Domains:

- Two-axis pan/tilt control.
- ESP32 or similar device communication.
- Mini program device control page.
- Court finding and preset positions.
- Auto framing integration.
- Device pairing and connection states.
- Safety boundaries and failure states.

## Confidentiality Rules

Do not expose:

- Factory/vendor details.
- Machining drawings.
- Mechanical structure drawings.
- Low-level control protocols.
- Private firmware secrets.
- Production calibration details.

Public website copy may describe hardware only as vision or future integration unless real launch is approved.

## Checklist

- Device states are explicit: disconnected, pairing, connected, moving, calibrating, error.
- Manual pan/tilt controls have limits and stop behavior.
- Presets are named, editable, and safe.
- Auto court finding clearly shows beta/future state if not real.
- Mini program UI handles connection loss.
- Hardware commands are never sent to production devices without approval.
- Safety and privacy implications are documented.

## Output Standard

Hardware-related delivery should include:

- What is UI mock, local simulation, firmware-facing, or production-connected.
- Control state model.
- Safety assumptions.
- Files changed.
- Verification steps.
- Any required hardware/API keys/credentials.

## Never Do

- Do not publish sensitive hardware design details.
- Do not connect to real devices or cloud device platforms without approval.
- Do not hardcode device credentials.

