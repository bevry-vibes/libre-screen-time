* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797964404000-device-colors-and-calendar-formatting.companion.md](1797964404000-device-colors-and-calendar-formatting.companion.md)

# Device colours, calendar formatting, and column navigation (v0.5.0)

## Goal

Give every device a persistent, visually distinct color with a right-click / hold color picker, and stop the calendar day-cell hour/minute formatting regression on macOS and iOS.

## Design

- **Persistent colors:** `DeviceColorStore` stores each device's color in `device-colors.json` (0600 on macOS) and `local-device-colors.json` for iPhone overrides. The first run on an existing install seeds existing devices with their legacy device-ID hash color so their colors do not change; fresh installs assign from the new palette.
- **Distinct palette:** seven non-blue, non-red swatches (orange, gold, lime, green, teal, purple, magenta) are assigned deterministically using the device-ID hash, rejecting any candidate whose CIE76 Lab distance from every existing device color is below 24. Blue comes last as a fallback only after the non-blue swatches are exhausted; red is excluded. Once assigned, a color never changes unless manually chosen.
- **Color picker:** device context menus include Choose Device Color, which opens a swatch popover anchored to the device card with a checkmark on the current color. The Mac sends `deviceColors` in `SyncSnapshotPayload`; `SyncedMacStore` merges synced colors and iPhone applies local overrides after synced colors.
- **Calendar formatting root cause:** duplicated formatter logic in both calendars and a conditional `usesSingleUnitDayTotals` check keyed off positive day values only. It skipped zero-usage available days (so real iOS data with a blank day bypassed the collapse and showed both units), collapsed macOS cells whenever data had an exact-hour or under-hour day even though macOS has room, and `dayCellDuration` dropped zero minutes/hours (`7h`, `32m`) instead of always rendering both units.
- **Shared formatting:** `UsageCalendarFormatting` in Core now owns both formats and is used by both apps. macOS day cells always show both units for positive totals (`8h 49m`, `7h 0m`, `0h 32m`). Week cells always use the compact dominant unit. iOS day cells show both units only when every available day has both units and the longest full label plus a 2-point margin fits the measured day-cell width; if any available day lacks both units (including zero, exact-hour, or under-hour days) or any label cannot fit, every iOS day cell switches together to the compact single dominant unit (`8h`, `7h`, `32m`).
- **Screenshots:** recaptured macOS and iPhone light/dark screenshots with synthetic Work Mac / Home iPhone data using distinct orange and purple device colors and the final day-cell formats.

## Verification

- `swift test`: 56 tests in 8 suites pass, including device color persistence, palette separation, blue fallback, legacy seeding, manual selection, sync color merge, and calendar format edge cases.
- macOS 0.5.0 rebuilt, signed, installed, relaunched; `/health` reports 0.5.0 and the live app shows full hours-and-minutes day totals with preserved device colors.
- iOS simulator and signed device builds succeed; screenshots captured from the simulator with synthetic data.
- README and DESIGN updated; screenshots refreshed.
## Quality sweep

- Removed orphaned week report extension scene/view/context files; moved the shared report context to `Apps/Shared/DeviceActivityReportContext.swift` and regenerated the Xcode project.
- Removed unused Core helpers/constants and throwing-path redundancy, removed the unused iOS badge view, fixed a test variable warning, and fixed the `IOSUsageRuntime` actor-isolation warning.
- Updated README, DESIGN, iOS/HTTP/scripts docs, and AGENTS storage notes for the current colour sync, calendar formatting, auth, and status behavior; removed a stray trailer from DESIGN.md.
- Verified `swift test` (56 tests in 8 suites), macOS Debug build, iOS simulator build, and signed iOS device build.

## Column navigation

- Calendar previous/next arrows also work for column selections: they move between adjacent columns in display order (Months → Weeks → each selectable weekday column), clamped at the first/last column; clicking the Week header highlights only week cells.

## Release

- Bumped macOS, iOS, and CLI version to 0.5.0.
- Added macOS dark mode screenshots alongside the light mode set, and refreshed the macOS Settings screenshot to use the installed app helper path.
- README now shows macOS and iPhone screenshots in both light and dark modes using synthetic `Work Mac` / `Home iPhone` data.
- Annotated signed tag `v0.5.0` includes release notes with a What heading and Full Changelog.
- Published release v0.5.0: https://github.com/bevry-vibes/libre-screen-time/releases/tag/v0.5.0 with `libre-screen-time-macos-arm64.zip` (SHA-256 c5b080df180cf84c9b1a14528131112f9f7c5e8efe3ad7a0fedbbbed892fba3a) and its `.sha256` asset.
- GitHub Actions release workflow was queued on `xcode-27` at publication time; release assets were built locally with the same Release/ad-hoc signing steps and uploaded. The workflow upload uses `--clobber` and overwrites the same asset names if it runs.
- macOS 0.5.0 Release built, signed with the Bevry identity, installed, and relaunched; `/health` reports 0.5.0. iOS signed Debug device build rebuilt, installed, and launched on the connected iPhone.
- `scripts/test.sh`: 56 tests in 8 suites pass; CLI, macOS, iOS simulator, and iOS device builds succeed.
