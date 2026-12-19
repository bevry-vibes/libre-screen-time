* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797658954000-open-screentime-bootstrap.companion.md](1797658954000-open-screentime-bootstrap.companion.md)

# Open Screen Time bootstrap

## Goal

Create a new public repository under `bevry-vibes` named `open-screentime`. The app observes macOS and iOS Screen Time and exposes it as a CLI, an MCP server, a local HTTP API, and Apple Shortcuts intents. The app is pure Swift and supports only the latest macOS 27 and iOS 27 releases.

## Scope

- Swift package `OpenScreenTimeCore`: query engine, formats, macOS providers, snapshot store, HTTP API, MCP server, App Intents.
- Swift package executable `open-screentime`: CLI, HTTP server, MCP stdio server.
- XcodeGen project:
  - macOS 27 menu-bar app with Full Disk Access detection and dashboard.
  - iOS 27 app with DeviceActivityReport extension, DeviceActivityMonitor extension, threshold ladder, Data Access path, and local HTTP API.
- Shortcuts intents: Check Screen Time (boolean, strictly more than a limit), Get Screen Time (minutes), Get Screen Time Summary (text), with device, application, and website filters.
- Docs, CI, release workflow, install and uninstall scripts, icon generator.
- Plan, companion, and owner action queue.

## Progress

- [x] Verify reciprocity compliance with agent-detect after adding the DeepSeek V4.1 Flash Fast variation to the model rule.
- [x] Research Dorothy's `screentime` command, Biome streams, knowledgeC.db, Apple Screen Time SDK interfaces, and open prior art.
- [x] Build and test OpenScreenTimeCore with 21 tests on synthetic fixtures and local read-only verification.
- [x] Build CLI and verify text, JSON, check, HTTP API, and MCP stdio and HTTP paths.
- [x] Build and sign the macOS 27 app bundle with the Bevry Self-Signing identity and bundled CLI helper.
- [x] Build the iOS 27 app, report extension, and monitor extension for simulator and unsigned device.
- [x] Confirm App Intents actions, entities, and App Shortcut phrases exist in app metadata.
- [x] Write README, DESIGN, AGENTS, and docs.
- [x] Commit, create the public GitHub repository, push, and release v0.1.0.
- [x] Generate the transcript companion.
- [x] Queue owner actions as tracked GitHub issues.

## Queued owner actions

1. Grant Full Disk Access to `Open Screen Time.app` in System Settings > Privacy & Security > Full Disk Access. Do not grant it to a terminal.
2. Approve the iOS device install on the connected iPhone (build needs an Apple Developer team and Family Controls capabilities).
3. Request Family Controls distribution entitlement for the app and both extensions at Apple.
4. Approve the iOS App Store listing, privacy policy, and screenshots.
5. Optional: verify Data Access on an EU device or Apple-provided development profile.
6. Optional: turn on Codecov or other services, if wanted.
