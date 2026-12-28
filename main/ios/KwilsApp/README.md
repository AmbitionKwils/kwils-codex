# Kwils iOS App

Native SwiftUI iOS MVP for badminton recording, local replay, offline queueing, upload sync, account state, and community interaction.

## Connected Features

- SMTP email-code registration, login, logout, Keychain token persistence, and startup session restoration.
- Protected community, upload, and profile entry points.
- AVFoundation camera preview, microphone capture, start, stop, local MOV persistence, local library, and local playback.
- Explicit camera and microphone permission handling with Settings fallback.
- Simulator fallback message when a real camera is unavailable.
- Local-first upload queue: recordings remain playable when offline and can be retried later.
- Real backend profile, cloud-video metadata, community feed, publishing, likes, comments, and official badminton-news hotspots.

## Intentional Placeholders

- Uploaded files use the local MVP server filesystem, not production object storage.
- Following relationships, favorites, direct messages, verified-coach routing, remote moderation, password recovery, membership, payment, smart-court hardware, and push notifications are not connected.
- AI highlight timestamps remain clearly labeled on-device Beta demonstrations.
- Text AI remains optional and requires an approved server-only DeepSeek key.

## Generate And Build

```bash
cd ios/KwilsApp
xcodegen generate
xcodebuild \
  -project Kwils.xcodeproj \
  -scheme Kwils \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  build
```

The checked-in Debug build currently targets the Mac LAN address used for device QA:

```text
http://192.168.2.135:8787
```

If the Mac receives a different LAN IP, update `KWILSAPIBaseURL` in `Kwils/Support/Info-Debug.plist` or override it with `KWILS_API_BASE_URL` in the Run scheme.

## Run On A Real iPhone

1. Start the backend on the Mac with `cd server && npm run dev`.
2. Put the Mac and iPhone on the same Wi-Fi network.
3. In the Xcode Run scheme, add `KWILS_API_BASE_URL=http://<MAC_LAN_IP>:8787`.
4. Build and run the `Kwils` scheme on the iPhone.
5. Accept the local-network prompt, then register or log in.
6. Open **录像**, grant camera and microphone permissions, record a short video, stop, play it locally, and tap **同步** if needed.
7. Turn off Wi-Fi, record another short video, confirm **待同步**, then reconnect and tap **同步**.

For a shared or public deployment, configure a real HTTPS API domain in `Info-Release.plist`. Release builds intentionally reject the placeholder `.example` domain.
