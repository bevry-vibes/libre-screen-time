* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797660658000-libre-screen-time-rename-and-scoped-permissions.companion.md](1797660658000-libre-screen-time-rename-and-scoped-permissions.companion.md)

# Libre Screen Time rename and scoped permissions

## Goal

Rename Open Screen Time to Libre Screen Time. Request only the exact permissions needed. Support free-account sideloading on the connected iPhone without App Store builds.

## Changes

- Renamed the app, package, modules, CLI, bundle identifiers, App Group, paths, environment variables, and repository to Libre Screen Time and `libre-screen-time`.
- Bumped the version to 0.2.0.
- macOS permissions: use folder-scoped Full Disk Access (macOS 27.3 Choose Folders) for two folders only: `~/Library/Biome/streams/restricted` and `~/Library/Application Support/Knowledge`. `~/Library/Biome/sync` is optional device metadata. A probe showed EPERM without a grant and the TCC service `kTCCServiceSystemPolicyPrivateFolders`.
- The macOS app shows live folder status, exact folder paths, copy paths, and System Settings links. It does not ask for all-files access.
- The HTTP API and MCP endpoint now run in the app process. The login agent opens the app with `open -g` through LaunchServices so the app bundle holds the TCC identity.
- The CLI and stdio MCP server use the app API first through `APIClient` and fall back to direct local reads. `--direct` forces direct reads.
- iOS entitlements split by configuration:
  - Debug: sideload entitlements (App Group only) for free Personal Teams.
  - Release: Family Controls entitlements for paid teams.
  - Data Access entitlement removed from defaults; it is an EU-only opt-in.
- The iOS app detects an embedded Family Controls entitlement and explains when a free-team sideload build cannot read Screen Time data.
- Removed App Store and TestFlight build targets from the docs and owner queue.

## Verification

- `swift test`: 23 tests in 5 suites pass, including a local HTTP server and API client test.
- macOS app builds and signs with the Bevry Self-Signing identity; CLI helper works through the HTTP API and MCP proxy.
- iOS simulator build passes.
- iOS unsigned device build passes.
- Signed device sideload is blocked until Developer Mode is enabled on the connected iPhone.

## Queued owner actions

1. Install the app and grant folder-scoped access to the two required folders.
2. Enable Developer Mode on the iPhone, then run `scripts/build-ios.sh --device --install` to sideload the free-team build.
3. Decide whether to join the paid Apple Developer Program for Screen Time data on iPhone.
