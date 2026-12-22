* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [usage-calendar-and-dashboard-v0.4.0.companion.md](usage-calendar-and-dashboard-v0.4.0.companion.md)

# Usage calendar, device cards, and dashboard refinements (v0.4.0)

## Goal

Deliver the month heatmap calendar, device card management, responsive usage dashboard, averages card, and iOS/ macOS polish as the v0.4.0 release.

## Changes

### Month heatmap calendar (macOS and iOS)
- Replace the Day/Week picker and weekly chart with a bounded scrollable month red heatmap calendar containing unique weeks from the earliest available sample through the current week.
- Keep only available weeks in the timeline, remove cell dimming, keep selection rings visible with internal grid padding, and use overlay scrollers on macOS.
- Add a vertical month-name column whose labels are clickable to select month totals, with a blue outline only while month filters are active and asymmetric top/bottom label whitespace.
- Add a faint grey divider between months with rounded bends, not wrapping the month or using a rounded frame.
- Add selectable weekday, week, and month column headings: weekdays select all available matching dates with plural headings and semicolon-separated year-tagged date pills; weeks and months select all visible weeks/months with pills such as `2026 W48 – 52` and `Nov – Dec 2026`; reselecting returns to today or advances as specified.
- Add adaptive calendar headers with date-range pills, selected totals, Today/Yesterday/weekday/week pills, iOS one-line shrinking and right-aligned totals when navigation buttons drop out.
- Add an averages card above the calendar with centered monthly/weekly/daily averages in equal thirds; on iOS wrap the word "average" onto its own line.
- Remove the old summary card, hints, footer, and Daily Usage chart.
- Optimize weekday report aggregation to a single pass over samples and add Core tests for selections, averages, weekday reports, date labels, and week labels.
- Use dominant-unit totals on narrow week cards and full hour+minute totals on day cells.

### Devices, bars, and website states
- Move device cards above the calendar with intrinsic sizing, baseline-aligned one-row layout or two-line fallback, centered group, rename/hide context menus, and iOS local rename overrides.
- Give selected device cards the same blue selection border as the calendar; add multi-device filtering and per-device stacked bar segments.
- Add responsive side-by-side Applications and Websites panes and a Websites empty state explaining that iOS and non-Safari websites are not yet trackable.
- Remove hover-preview behavior and swipe-to-hide; add iOS device-card tap selection.

### Platform, docs, and build tooling
- Keep Mac Sync encrypted snapshots, retention sync, and local aliases working with updated UI.
- Update README to consumer-focused documentation with capitalized headings and macOS screenshots plus iOS light/dark screenshots for Today, Week W51, Month December, Mac Sync, and Settings; move technical references into DESIGN.md.
- Update DESIGN.md, docs/ios.md, project.yml, and generated Xcode project; remove obsolete WeeklyUsageChart.swift and add UsageCalendarMonthDivider.swift.
- Add friendly display names for all encountered app bundle identifiers across local usage history, synced snapshots, knowledgeC, and installed app metadata (including Moeka, Suzuri, Gmark, Markion, Desk View, Prologue, eero, 1Password, Kindle, Shortcut Droplet, and system utilities).
- Add follow-up task in project notes to make the calendar vertically resizable later.

## Verification

- `swift test`: 51 tests in 7 suites pass.
- macOS Release build succeeds and app installs and launches; iOS simulator and signed Debug device builds succeed and install on the connected iPhone.
- Automated iOS simulator screenshot capture verified day, week W51, month December, Mac Sync, and Settings tabs in light and dark appearances with synthetic demo data.
- Automated Mac rapid-click checks verified weekday header toggling and selection behavior.
- Catalog coverage tests verify the newly added friendly names; 51 tests in 7 suites pass.
- Screenshots use synthetic demo data only (Work Mac / Home iPhone).

## Release

- Bumped macOS, iOS, and CLI version to 0.4.0.
- Commits pushed to origin/main: core, UI, consumer README/screenshots, 0.4.0 release, app-name catalog additions, and plans/companions.
- Annotated signed tag v0.4.0 includes the catalog fixes and plans/companions; release notes include What's changed since v0.3.6 and Full Changelog.
- Published release v0.4.0: https://github.com/bevry-vibes/libre-screen-time/releases/tag/v0.4.0 with `libre-screen-time-macos-arm64.zip` (SHA-256 ed5b79fe609557d7eeab5909ee1da73956d2dcfdaa47646e88be230f1c6e52ec) and its `.sha256` asset.
- GitHub Actions CI and release workflows were triggered for main and tag v0.4.0 but remained queued on the xcode-27 runner; release assets were built locally with the same Release/ad-hoc signing steps and uploaded.
