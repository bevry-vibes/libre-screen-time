* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797665341787-mac-to-iphone-sync.companion.md](1797665341787-mac-to-iphone-sync.companion.md)

# Mac to iPhone encrypted sync

## Goal

Give the free-team iOS app useful Screen Time data by syncing macOS Screen Time to the iPhone over Bonjour with encryption safe for public Wi-Fi, plus an App Intent to refresh the sync.

## Design

- Bonjour service `_libre-screen-time._tcp` on port 47130, served by a second HTTP listener in the Mac app process with only the encrypted sync routes.
- Mac and iPhone each hold a persistent X25519 key pair. Pairing uses a single-use 6-digit code valid for 5 minutes with HMAC-SHA256 authentication in both directions.
- Pull requests and responses are sealed with AES-256-GCM using the X25519 shared key via HKDF-SHA256, authenticated additional data, random request IDs, a 5-minute timestamp window, and replay rejection.
- Snapshots cover up to 14 days (default 7) and rewrite the Mac's local device to `mac-<public key prefix>`.
- The iPhone stores paired Macs and snapshots in its app container with file protection, shows synced Mac data in the Today tab, and uses it for reports, App Intents, and the HTTP API when no own Screen Time data is available.
- New App Intent `RefreshScreenTimeSyncIntent` and App Shortcut phrases in both apps. On iOS it pulls from paired Macs; on Mac it refreshes the local snapshot.
- Manual host:port pairing and refresh fallback for networks that block mDNS.
- macOS and iOS Info.plist entries for Local Network usage and `NSBonjourServices`.

## Verification

- `swift test`: 29 tests in 6 suites pass, including pairing, wrong-code single-use, expiry, replay, tamper, unauthorized, crypto roundtrip, snapshot store, and NWConnection transport against a real local HTTPServer.
- macOS app builds, signs, and includes the new intent and App Shortcut phrases in metadata.
- iOS simulator and unsigned device builds pass. Signed Debug build installed on the iPhone; launch was blocked only because the phone was locked.
- Physical pairing and Bonjour discovery between the Mac and iPhone remain for owner verification.

## Owner actions

1. On the Mac, approve the Local Network prompt when the app advertises the sync service, then click Show Pairing Code.
2. On the iPhone, open Libre Screen Time, Mac Sync tab, Find Macs, Pair, and enter the code.
3. Confirm the Today tab shows synced Mac data, then run the Refresh Screen Time Sync intent or phrase in Shortcuts.
