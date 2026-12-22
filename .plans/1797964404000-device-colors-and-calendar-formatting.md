* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797964404000-device-colors-and-calendar-formatting.companion.md](1797964404000-device-colors-and-calendar-formatting.companion.md)

# Device colors and calendar formatting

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
- macOS 0.4.0 rebuilt, signed, installed, relaunched; `/health` reports 0.4.0 and the live app shows full hours-and-minutes day totals with preserved device colors.
- iOS simulator and signed device builds succeed; screenshots captured from the simulator with synthetic data.
- README and DESIGN updated; screenshots refreshed.
