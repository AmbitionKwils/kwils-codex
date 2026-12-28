---
name: kwils-ai-video-skill
description: Use for Kwils AI video clipping, badminton court recognition, auto framing, FFmpeg processing, AI provider adapters, mock provider design, task status, and highlight generation pipelines.
---

# Kwils AI Video Skill

## Responsibilities

Own the AI video processing architecture and implementation plan for Kwils.

Focus areas:

- Long video to highlight clips.
- Badminton rally or key-moment detection.
- Court recognition.
- Auto framing/cropping.
- FFmpeg processing.
- Provider adapter interface for custom AI APIs.
- Mock provider for local/dev demos.
- Task queue and status updates.

## Pipeline Principles

- Separate upload, task creation, processing, result storage, and publishing.
- Keep provider-specific code behind adapters.
- Support a mock provider for local development and demos.
- Show real task states instead of fake instant success.
- Preserve original video where required.
- Treat user videos as private data.

## Checklist

- Task lifecycle is explicit.
- Input video validation exists.
- FFmpeg command behavior is documented and bounded.
- Provider adapter interface is stable.
- Mock provider can return deterministic demo results.
- Processing failures are visible to the client.
- Generated clips include metadata: source, timestamps, duration, style, status.
- No real paid AI provider calls happen without user approval and API keys.
- No claims imply AI quality beyond current implementation.

## Output Standard

AI video delivery should include:

- Pipeline diagram or concise flow.
- API/task contract.
- Provider adapter shape.
- Mock provider behavior.
- FFmpeg commands or library usage.
- Cost/API-key implications.
- Verification steps.

## Never Do

- Do not call real AI APIs without explicit approval.
- Do not upload private videos to external services without approval.
- Do not claim production AI accuracy from mock/demo results.

