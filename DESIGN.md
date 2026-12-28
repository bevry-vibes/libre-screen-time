# Design

## Problem and goals

People want to use their Screen Time observations in automations and tools. Apple shows Screen Time in Settings and provides a narrow API for parental controls. Libre Screen Time collects the observations that are available locally and exposes them in four forms: a CLI, an MCP server, a local HTTP API, and Apple Shortcuts intents.

Goals:

- Read the Screen Time data that macOS and iOS already record. Do not build a second activity tracker.
- Keep all data on the device. No accounts, no upload, no telemetry.
- Provide one shared query model across all four surfaces.
- Answer the Shortcuts question "has the user had more than X time on screen today, altogether for all apps" with optional filters for device, application, and website.
- Use pure Swift for all app, library, CLI, and test code.
- Support only the latest Apple releases: macOS 27 and iOS 27.

Non-goals:

- Blocking or shielding applications. Libre Screen Time observes; it does not enforce limits. Cape and Habits First do enforcement.
- Family Sharing management for children.
- Cross-device sync of Libre Screen Time's own data. It reads Apple's synced Screen Time data where macOS provides it.
- Supporting older macOS or iOS releases.

## Architecture

The repository has one Swift package and one XcodeGen project.

- **LibreScreenTimeCore** (Swift package library, macOS 27 and iOS 27):
  - models: `UsageSample`, `DeviceInfo`, `UsageQuery`, `UsageReport`, `ThresholdEvaluation`, `SourceStatus`;
  - query engine: `UsageAnalytics` applies time clipping, device filters, content filters, aggregation, and threshold checks; calendar formatting lives in `UsageCalendarFormatting`;
  - formats: SEGB v2 reader, minimal protobuf decoder, Apple time conversion, text formatting;
  - runtime stores: `RetentionStore`, `DeviceAliasStore`, `HiddenDeviceStore`, and `DeviceColorStore` (persisted distinct device colours);
  - macOS providers: `BiomeProvider`, `KnowledgeCProvider`, `SQLiteSnapshot`, `MacUsageService`;
  - snapshot store and provider registry: `SnapshotStore`, `SnapshotReporting`, `LibreScreenTimeRuntime`;
  - servers: `HTTPRouter`, `HTTPServer`, `MCPHandler`, `MCPStdioServer`;
  - App Intents: `GetDevicesIntent`, `GetApplicationsIntent`, `GetWebsitesIntent`, `CheckScreenTimeIntent`, `GetScreenTimeIntent`, `GetScreenTimeSummaryIntent`, plus entities and queries.
- **libre-screen-time** (Swift package executable, macOS): the CLI, which also runs `serve` and `mcp`.
- **Libre Screen Time.app** (macOS app target): SwiftUI menu-bar app and dashboard. It registers `MacUsageService` with `LibreScreenTimeRuntime` and bundles the CLI at `Contents/Helpers/libre-screen-time`. The App Shortcuts provider lives in the app target.
- **Libre Screen Time.app** (iOS app target): SwiftUI app. It registers `IOSUsageRuntime` with `LibreScreenTimeRuntime`. It embeds the two extensions below. The App Shortcuts provider lives in the app target. Debug builds use empty sideload entitlements; Release builds add Family Controls and App Groups.
- **LibreScreenTimeReport.appex**: `DeviceActivityReport` extension. It renders today's report inside the app.
- **LibreScreenTimeMonitor.appex**: `DeviceActivityMonitor` extension. It records threshold callbacks in the App Group. `ThresholdLadder.swift` is compiled into both the app and the monitor extension.

The CLI, HTTP API, MCP server, and macOS App Intents all call `UsageReporting`. On macOS the provider is `MacUsageService`. On iOS the provider is `IOSUsageRuntime`. When no provider is registered, the runtime falls back to `SnapshotReporting`, which reads the snapshot file.

## Data sources on macOS

Native `FamilyControls`, `DeviceActivity`, and `ManagedSettings` are not usable for this purpose on macOS 27. The SDK marks `AuthorizationCenter`, `DeviceActivityCenter`, `DeviceActivityData`, and `DeviceActivityFilter` unavailable on native macOS. `DeviceActivityAuthorization` exists on macOS, but it does not expose usage data.

macOS keeps Screen Time observations in two places, both protected by TCC folder-scoped grants. On macOS 27 a bundle-ID app without a grant receives EPERM. The system log names `kTCCServiceSystemPolicyPrivateFolders`. On macOS 27.3 the user grants only the two folders the app needs in System Settings > Privacy & Security > Files & Folders: `~/Library/Biome` and `~/Library/Application Support/Knowledge`. The `~/Library/Biome` parent covers both the Biome streams and sync metadata, so no subfolder grants are requested. The Full Disk Access deep link is retired in 27.3 and the Full Disk Access pane no longer pre-populates apps from access attempts. Files & Folders may also omit the app from its list and from + > Recently Requested: denied private-folder probes are denied with DB Action: None, so no TCC record is stored. The user adds the app with + > Choose App… (Command-Shift-G to paste the app path), then clicks the info button and adds the two folders with + (Command-Shift-G to paste each copied path).

1. **Biome streams** under `~/Library/Biome/streams/restricted`:
   - `ScreenTime.AppUsage/local`: SEGB v2 files. Each protobuf payload has field 1 = start flag (1 start, 0 stop), field 2 = fixed64 Unix seconds, field 3 = bundle identifier, field 5 = trusted flag.
   - `App.InFocus/local` and `App.InFocus/remote/<uuid>`: SEGB v2 files. Payload has field 3 = start flag, field 4 = fixed64 Core Data seconds (since 2001), field 6 = bundle identifier. Remote folders hold usage synced from other devices on the Apple Account. Only folders with at least one written record are listed as devices.
   - `App.WebUsage/local`: SEGB v2 files. Payload has field 1 = visit UUID, field 2 = Core Data time, field 3 = event type (1, 2, or 3), field 4 = URL, field 5 = domain, field 6 = browser bundle identifier. A visit runs from the first type 3 event, or the first event, to the last type 1 event.
   - `~/Library/Biome/sync/sync.db` table `DevicePeer`: device identifier, `name` (empty on current macOS and iOS builds), OS build in `model`, and platform code: 1 iPad, 2 iPhone, 3 Mac desktop, 4 Mac portable, 5 Apple TV, 6 Apple Watch, 7 HomePod, 8 Vision. The parent `~/Library/Biome` grant covers this database. When `name` is empty, label remote devices by platform and identifier prefix, such as "Synced iPhone 96C9457C" or "Synced Apple TV BB66DDD8".
2. **knowledgeC.db** at `~/Library/Application Support/Knowledge/knowledgeC.db`:
   - `/app/usage` rows: `ZVALUESTRING` = bundle identifier, `ZSTARTDATE` and `ZENDDATE` = Core Data seconds.
   - `/app/webUsage` rows joined to `ZSTRUCTUREDMETADATA`: web domain and URL. `ZVALUESTRING` holds the browser bundle identifier.
   - `ZSOURCE.ZDEVICEID` marks rows synced from another device.
   - The database is live and uses a write-ahead log. Libre Screen Time copies the database, `-wal`, and `-shm` files to a private temporary folder, reads the copy, and deletes the folder.

SEGB v2 file layout, measured on macOS 27:

- `0x00`: "SEGB"
- `0x04`: UInt32 entry count
- `0x08`: Double creation time in seconds since 2001
- `0x10`: 16 bytes of bookkeeping
- `0x20`: entries on 4-byte boundaries, each with UInt32 CRC-32, 4 unused bytes, and payload
- end: 16-byte trailers written backwards; UInt32 end offset relative to `0x20`, UInt32 state (1 written, 3 deleted, 4 bookkeeping), Double entry time

Only written entries with a valid CRC-32 are read.

### Source selection on macOS

- Local Mac application usage: Biome `ScreenTime.AppUsage` when it has records in the query range; otherwise knowledgeC `/app/usage` for local rows.
- Synced device application usage: Biome `App.InFocus/remote/<id>` when it has records in the query range; otherwise knowledgeC synced rows for that device.
- Website usage: knowledgeC `/app/webUsage` when it has records in the query range; otherwise Biome `App.WebUsage`.
- Pseudo applications `com.apple.loginwindow`, `com.apple.IdleScreen`, `com.apple.springboard`, and `com.apple.backboardd` are excluded.
- Foreground spells pair start and stop events. A new start closes any other open application. A spell with no end is closed at the next application start, at 30 minutes, or now, whichever comes first.
- Device names: the local Mac uses its host name. Remote devices use `DevicePeer.name` when present, then a platform-aware fallback with the first 8 characters of the UUID such as "Synced iPhone 96C9457C" or "Synced Apple TV BB66DDD8". Apple leaves `DevicePeer.name` empty on current builds, so the fallback is the normal result. User aliases in `~/Library/Application Support/LibreScreenTime/device-aliases.json` (0600) override names for the dashboard, reports, CLI, HTTP API, snapshots, and iPhone sync; an empty alias resets to the default name. The dashboard edits the alias inline from the device name: click selects all, Return saves, Escape cancels.
- Dashboard bars: each device gets a persistent colour stored in `~/Library/Application Support/LibreScreenTime/device-colors.json` (0600). The first run on an existing install seeds each known device with the colour it already displayed from the legacy device-ID hash, so existing device colours do not change. New devices are assigned deterministically from the palette in `DeviceColorPalette`, choosing a swatch whose CIE76 Lab distance from every already-stored device colour is at least 24; the seven non-blue, non-red swatches (orange, gold, lime, green, teal, purple, magenta) are used first and blue is only a fallback once none of those is sufficiently distinct, while red is never offered as a device colour; if no swatch clears the threshold, the farthest swatch is used. Once assigned, a device colour stays fixed until the user chooses another swatch. Application and website bars are stacked by device using per-item device seconds. Clicking device cards toggles a multi-device filter that recalculates heatmap values, bar values, ordering, and totals to the selected devices. Clicking selected cards clears the filter; the hover-preview mode was removed because the calendar and device-card selection model makes it redundant. Device cards show every known visible device without a heading or per-card totals, size to their content with one-row or stacked two-line layouts, and center as a group. With no active device filter, every card shows a checked badge but no active highlight; selected subsets show checks and the same blue selection border used by the calendar only on included cards (the card tint remains device-coloured). Device names are plain clickable selection targets unless rename mode is active; right-clicking a card opens Rename, Choose Device Color, and Hide (`Choose Device Color` opens a swatch popover pointing at the card), and Rename always cancels any prior rename, resets to the active name, switches only the name into the inline text field with select-all, Return to save, and click-away or Escape to cancel.
- Application names: AppNameCatalog.australianTopApps covers the top 100 free and top 100 paid Australian App Store apps. AppNameCatalog.commonAppNames covers common Apple system and service bundle identifiers, cross-platform Mac/iPhone/tvOS apps, and developer identifiers. MacUsageService also scans installed Mac apps (skipping empty display names and preferring catalogue names) so local names resolve from Info.plist when available. UsageAnalytics resolves blank or raw-identifier sample names through the catalogue. Truly unknown bundle identifiers display as the bundle identifier. Website visits from knowledgeC are capped at 6 hours and clipped to matching browser foreground intervals per device.

## Data sources on iOS

The iOS app uses Apple's Screen Time frameworks. Three paths exist.

### 1. DeviceActivityReport extension (all regions)

- The app embeds `DeviceActivityReport(.today, filter:)` with an hourly segment filter for today.
- The extension receives `DeviceActivityResults<DeviceActivityData>` and computes the total, top applications, and top websites.
- Apple isolates report extensions in a read-only sandbox. Values cannot be exported to the app, the App Group, or the network. The report is display-only.
- Without Data Access, application and placeholder names are limited to `localizedDisplayName` when Apple provides it.

### 2. DeviceActivityData data access (iOS 27, EU customers)

- `DeviceActivityData.activityData(filteredBy:using:)` returns `DeviceActivityData` directly in the app process.
- It needs the `com.apple.developer.family-controls.app-and-website-usage` entitlement and authorization status `.approvedWithDataAccess`.
- Apple limits customer installs to devices in the EU signed in with an EU Apple Account. Development and testing can use it in other regions with an Apple-provided provisioning profile.
- Only one app per device can hold `.approvedWithDataAccess`. When another app takes it, the status resets to `.notDetermined`.
- The app converts hourly segments (ranges up to two days) or daily segments (longer ranges) into `UsageSample` values with real bundle identifiers, display names, and web domains. It writes an App Group snapshot. App Intents and the HTTP API then serve exact reports with device, application, and website filters.
- `.cached` is tried first; `.live` is the fallback.

### 3. DeviceActivity threshold ladder (all regions, no data access)

- One repeating daily `DeviceActivitySchedule` runs from 00:00 to 23:59.
- Events exist for each step from 5 minutes to 23 hours 55 minutes by default, with `includesPastActivity: true` and empty application, category, and web domain sets. Empty sets mean all activity.
- The monitor extension records the highest reached threshold for the day in App Group `UserDefaults`.
- The app estimates usage as the midpoint between the reached threshold and the next threshold. The result is marked as an estimate.
- Filtered queries cannot use the ladder and return an error with a clear explanation.
- Event registration has 287 events at the 5-minute step. Registration time and exact event limits on device are unverified.

## Mac to iPhone sync protocol

The free Personal Team build has no Family Controls entitlement. Mac Sync sends encrypted macOS Screen Time snapshots to the iPhone over the local network.

- **Transport:** Bonjour service `_libre-screen-time._tcp`, advertised by a second `HTTPServer` on port 47130 in the Mac app process. The iOS app discovers it with `NWBrowser` and talks HTTP/1.1 over `NWConnection`. A manual `host:port` option uses `URLSession`. The general HTTP API stays on loopback 47129.
- **Mac identity:** a persistent X25519 key pair stored in `~/Library/Application Support/LibreScreenTime/sync-state.json` (0600) with paired iPhone public keys.
- **iPhone identity:** a persistent X25519 key pair stored in the app container `mac-sync.json` with paired Macs and synced snapshots.
- **Pairing:** the Mac shows a single-use 6-digit code valid for 10 minutes in a **Pair with iPhone** window. Tapping **Pair** on the iPhone sends `GET /v1/sync/info?requestPairing=1` so the Mac app opens that window and starts a code if none is active; the code is never returned over the network. The iPhone derives an HMAC key from the code with HKDF-SHA256 and sends `HMAC("pair|v1|iphone|macPub|iphonePub")` with its public key. The Mac verifies it, consumes the code on any attempt, stores the iPhone public key, and returns `HMAC("pair|v1|mac|macPub|iphonePub")`. The iPhone verifies the Mac response and removes the mac from the discovered list so it moves to **Paired Macs**. Both sides derive the sync key from X25519 and HKDF-SHA256 with the sorted public keys.
- **Pull:** the iPhone sends an AES-256-GCM sealed `SyncPullPlaintext` with a random request ID, Unix timestamp, and day count to `POST /v1/sync/pull`. Authenticated additional data binds the Mac public key and iPhone public key. The Mac checks pairing, decrypts, rejects timestamps outside 300 seconds, rejects reused request IDs, builds the snapshot, and returns an AES-GCM sealed `SyncSnapshotPayload` bound to the request ID.
- **Retention:** both apps store a retention policy in `retention.json` (0600): Unlimited, 3 months, 1 month, 3 weeks, 2 weeks, 1 week, 3 days, or Today. The same file format and `RetentionStore` live in Core. `RetentionSetting` carries the policy plus an `updatedAt` timestamp. On each encrypted pull the iPhone sends its setting; the Mac applies it only when it is newer than the Mac setting (last-write-wins), then returns the effective setting in `SyncSnapshotPayload.retention`. The iPhone applies a newer Mac setting and prunes stored snapshots. The setting therefore syncs in both directions without a new endpoint. The legacy `days` field remains on the wire but is ignored by the current Mac server.
- **Snapshot:** the Mac collects only the retained window for the effective policy: Unlimited reads all available data, Today starts at local midnight, 3 days/1 week/2 weeks/3 weeks include today and the previous 2/6/13/20 days, and 1 month/3 months subtract calendar months. The Mac rewrites its local device to `mac-<public key prefix>`. Remote devices synced to the Mac keep their UUIDs. The iPhone merges all synced Mac snapshots filtered by its retention policy. When the iPhone has no own Screen Time data, `report`, App Intents, and the HTTP API answer from the synced snapshots.
- **App Intent:** `RefreshScreenTimeSyncIntent` calls `refreshSync()` on the active provider. On iOS it discovers paired Macs, pulls, and summarizes the result. On Mac it refreshes the local snapshot. App Shortcut phrases are registered in both app targets.
- **What is exposed in plaintext:** the Bonjour service name (Mac host name), the Mac public key, protocol version, and pairing availability. No Screen Time content.
- **Month heatmap calendar:** both macOS and iOS drop the separate Day / Week picker in favour of a continuously scrollable vertical calendar of unique weeks across available data. The timeline is bounded to the week containing the earliest available sample through the week containing the current day: no padding weeks before or after available data are rendered, and the scroll viewport shrinks when all available weeks fit, preventing scrolling beyond available data. A small internal grid inset keeps selection rings on edge rows fully visible without adding scrollable empty weeks, and the column-heading row sits tightly above the grid so there is minimal vertical whitespace between headings and cells. Rows use one pass of daily buckets from the timeline sample set, with red heatmap cells using stepped red opacities and shades; week-number cells are heatmapped separately by weekly total and contain both the week number and its total. Day-cell formatting is fixed per platform through the shared `UsageCalendarFormatting` helpers. macOS day cells always show both units together because the wide cells have room (`7h 39m`, `1h 0m`, `0h 32m`; under-minute totals show seconds such as `45s`, and labels may scale down to 70%) so no day looks like a different unit format. iOS day cells show the same both-unit format only when every available day can fit it (all available days have non-zero hours and minutes, and the longest full label plus a two-point margin fits the measured day-cell width); if any available day lacks both units (including an empty, exact-hour, or under-hour day) or any full label cannot fit, every iOS day cell switches together to a single dominant unit (`7h`, `1h`, `32m`). Week cell totals always use that compact single unit on both platforms so the narrow week cards are not cramped. Column heading labels share a compact, equal semibold text size (the Month heading is no longer smaller than the others). When a device filter is active, day cells and week totals use only those devices' seconds and rescale to the filtered maximum. Text on heatmap cells uses primary contrast colour rather than blue on red. Unselected day and week cells are never dimmed or faded based on the active month or selection; only the blue selection ring marks the selected day or week, and disabled dates outside the available range keep their disabled state. Consecutive months are separated by a faint grey divider stroke drawn only along internal cell edges between adjacent months, not around the outer perimeter, with no wrapping outline and no rounded frame; each bend where the divider steps between days is smoothly rounded (day cells follow their own calendar month, boundary week cells follow their touching month). The divider steps through the grid gaps so a boundary day such as 30 November stays grouped with November within a December-owned week while the month-name column itself stays background-free. A new column left of the week numbers spells the month name vertically (for example D E C E M B E R), falling back to a rotated single-line month name when a partial month block is too short for stacked letters; clicking or tapping a month label selects that month's totals and centers its block, clicking the already-selected month label again returns to today and scrolls back to the current day, and only the active month filter's label block gets a blue outline, while day/week filters show no blue month outline and inactive labels have no background or border; the selected month's outline is taller than its block by one block-spacing on both top and bottom, giving single-row months like November visible top and bottom whitespace, with its bottom edge capped at the next month's top edge; the top expansion applies only to the first month block, while later blocks (such as December) keep their top edge aligned to their own block so they do not extend into the previous month's whitespace. Month day and week cells have no month outline (selected day/week rings and month navigation stay blue). The Month and Week column headings are clickable/tappable buttons with the tooltips "Select all visible Months" and "Select all visible Weeks"; clicking them selects all visible months or weeks, with heading Months/Weeks and pills such as Nov – Dec 2026 (cross-year Nov 2025 – Jan 2026) or 2026 W48 – 52, highlighting the month labels or week cells blue, and clicking the already-selected heading again returns to today; there is no second select-all state for week/month headers. Weekday column headers use the tooltip/accessibility label "Select all Wednesdays" and select the entire weekday column across all available dates, marking matching day cells with the blue ring and tinting the weekday header blue; the heading is the plural weekday (Wednesdays) and the pill is a semicolon-separated grouped date list with the year attached (for example 25 Nov; 2, 9, 16 Dec 2026, or 24 Dec 2025; 7 Jan 2026 across years). Once that weekday column is selected, its heading has no hover and clicking it again unselects the weekday column and selects the month with the majority of visible weekdays for that weekday. Navigation arrows step day, week, and month selections by one period; for column selections they move between adjacent columns in display order: Months → Weeks → each selectable weekday column (Monday through Sunday in the calendar's first-weekday order), both forward and backward, clamped at the first/last column. Steps scroll the target week or month into view. Disabled calendar controls have no hover tooltip, while every selectable calendar control has one. The current day is selected by default (day totals). Clicking a day selects that day, clicking a week number selects that week (weekly total and aggregated lists) and marks every available day cell of that week with the blue selection ring just as weekday selection marks all matching days, and clicking the selected day or week again selects month totals; the Weeks heading highlights only the week cells blue (day cells keep their heatmap look without selection rings); month summaries and month-filter headers show the month's available data date range (from max month start/earliest day through min month end/current day) instead of a generic month-totals label. Previous/next arrows step the current selection by one day, week, or month and step between adjacent column selections (Months, Weeks, then each weekday column, forward and backward, clamped at the column bounds), scrolling the target week or month into view; scrolling never changes a day/week filter, and while month totals are active manual scrolling selects the majority visible month once another month has more visible week weight. Week number cells belong to their majority-owned month block, so selecting a boundary week keeps its month context consistent. Today scrolls to and selects the current day. Calendar weeks, week numbers, timeline day buckets, month blocks, month labels, and the vertical month name live in Core (`UsageCalendar`, `UsageCalendarTimeline`, `UsageCalendarMonthBlock`, `UsageMonthReport`). Device colours remain persistent for per-device segments, while unsegmented progress bars use red. The calendar header adapts to the selection: a day uses a year-month-date heading (for example 2026 December 22) with a Today, Yesterday, or weekday-name pill; a week uses a year-and-spelled-week heading (for example 2026 Week 52) with the plain date-range pill; a month uses a year-and-month heading (for example 2026 December) with the available-data range pill; the Weeks, Months, and plural weekday headings use their respective aggregate pills. The selected filtered total (and estimate badge when needed) sits right after the pill; on macOS the total is centered in the header and stays directly after the date pill, while on iOS the heading, date pill, total, and optional estimate badge all share a single line and uniformly scale down through stepped font sizes until they fit; the navigation buttons appear beside that headline only when the complete natural-size headline fits with them, otherwise prior/next/Today are dropped together and the headline total is aligned to the right edge of the row while the heading and pill stay left. There is no separate summary card or bottom footer, and the old hint text, hover-preview copy, daily-average line, and sync/encryption verbosity are removed. On both macOS and iOS a separate averages card above the calendar shows the monthly average (left), weekly average (middle), and daily average (right) computed across the available timeline (fractional covered months, average week, and average day) for the active device filter, with each label and value centered in its equal one-third column; on iOS the word "average" wraps onto its own centered second line for each label so all three labels keep comfortable horizontal whitespace. macOS and the iPhone synced dashboard use the same calendar; the macOS menu bar always shows today.
- **Retention enforcement:** `MacUsageService.collect(in:)` clamps every read interval to the retention cutoff, so Biome file discovery, knowledgeC SQL, website reads, snapshots, suggestions, CLI/HTTP/MCP direct queries, and Mac-to-iPhone sync never fetch usage before the cutoff. Mac source selection between Biome and knowledgeC is per calendar day so a multi-day week or month query cannot lose knowledgeC-only days when Biome covers another day of the same week. iOS clamps local `IOSUsageRuntime` queries and report-extension week intervals, and `SyncedMacStore.combinedSnapshot(policy:)` plus `pruneSnapshots(policy:)` filter and remove samples older than the cutoff on the iPhone. The retention picker lives in macOS History Retention and iOS Settings > History Retention.
- **Device alias and colour sync:** the Mac includes its `deviceAliases` map (including the local Mac alias keyed by its synced `mac-<prefix>` id) and its `deviceColors` map (keyed by the same synced device ids) in `SyncSnapshotPayload`. `SyncedMacStore.combinedSnapshot` applies the latest aliases to devices and sample names and merges valid device colours, so renamed devices and chosen colours appear on the iPhone with the next encrypted pull. The iPhone triggers a background refresh when it becomes active. A rename made on the iPhone is stored in local-device-aliases.json as a local override applied after synced aliases; a colour chosen on the iPhone is stored in local-device-colors.json as a local override applied after synced colours. Devices without a synced colour fall back to their legacy device-ID hash colour so existing snapshots keep their colours.
- **Application names:** `AppNameCatalog.commonAppNames` covers common macOS, iOS, tvOS, system service, Australian App Store, and developer bundle identifiers; `AppNameCatalog.builtInName` resolves them. `UsageAnalytics.report` falls back to the catalog when a sample has no name or a raw bundle identifier, and `MacUsageService.installedApplications` skips empty display names and prefers the catalog's friendly name.
- **Website usage sanity:** `KnowledgeCProvider.webSamples` caps each visit at 6 hours (matching Biome), and `MacUsageService` clips website samples to matching browser foreground intervals per device. This keeps stale open web-usage rows from inflating website totals beyond browser usage.
- **iOS refresh responsiveness:** `MacSyncController` runs discovery, encrypted pulls, snapshot writes, retention sync, and pruning in detached background work; `SyncedUsageModel` computes month and selected reports off the main actor and recomputes selection from cached snapshots. The iOS calendar stays interactive while a sync is in progress, and taps made during a background reload are preserved rather than overwritten by the completed reload.
- **macOS window and hiding devices:** the macOS window uses a floating Liquid Glass capsule tab bar at the bottom of the window with Usage, Mac Sync, and Settings tabs mirroring the iOS tabs, leaving the titlebar for the window title and refresh control, with compact top padding below the titlebar and enough bottom clearance below the scrolling content to keep every row clearly above the floating tab bar. The main scroll view uses overlay scrollers so switching between days and weeks never shifts the layout when the scrollbar appears or disappears. Usage places device cards, then the averages card, then the calendar, then the device-filtered application and website lists; device cards have no heading and no per-card totals, always show every known visible device even when it has no usage in the selected period, and size to their content: content stays on one row when it fits with the device type sharing the device name's text baseline, otherwise the device name drops to a second line, with the card group centered; with enough width, Applications and Websites render side by side in two equal panes (Applications left, Websites right), falling back to stacked sections on narrow windows; when a selection has no website data, the Websites column still appears with its heading, a "No website data for this selection." message, and a note that iOS websites and non-Safari websites are not yet trackable. Mac Sync holds the iPhone pairing and sync controls; Settings holds History Retention, Hidden Devices, Automation, and Sources. The menu bar menu shows only today's total plus actions. Right-clicking a device card opens Rename, Choose Device Color, and Hide; Choose Device Color opens a swatch popover pointing at the card, Rename activates inline editing of the device name only, and Hide persists the device ID in `hidden-devices.json` (0600). `MacUsageService` excludes hidden device samples and devices from reports, snapshots, API/CLI answers, and suggestions while retaining all devices for the Settings Hidden Devices list and Unhide action.
- **iOS dashboard:** the iOS Usage tab uses the same device cards, averages card, calendar, and bar layout as the macOS dashboard for the synced snapshot. The selected total lives in the calendar header right after the exact-date pill (with estimate badge when needed), and the averages card centered in equal one-third columns sits above the calendar; refresh uses the page's pull-to-refresh gesture. The verbose sync/encryption copy, daily-average line, and scroll hint are removed. Device cards use the shared colour helpers (`Apps/Shared/DeviceVisualStyle.swift`) backed by `DeviceColorStore` and platform symbols, always list every known device without a heading or per-card totals, size to their content with one-row or stacked layouts, and tapping a device toggles multi-device filtering. Holding or force-touching a device card opens the Rename, Choose Device Color, and Hide context menu; Choose Device Color opens a swatch popover pointing at the card and saves a local colour override, Rename always resets to the active name, enters inline edit, and selects all, saving a local alias override, while Hide removes the device. Swipe-to-hide is removed; Settings lists hidden devices with an Unhide button, backed by `hidden-devices.json`. Applications and websites render stacked device-coloured bars and recompute ordering, bar maxima, and totals for the selected devices; they sit side by side in equal panes when width supports two 300-point columns and otherwise stack vertically; the Websites section remains with its heading, a no-data message, and the iOS/non-Safari tracking note whenever the selection has no website data, while Applications is hidden if empty. The iOS page uses custom page headers with hidden navigation bars, grouped cards, and compact status cards so the synced data is first on the Usage tab. The report extension view uses the same typography and bar geometry for local Screen Time reports.

## Query and aggregation rules

- Time ranges are local calendar days for `today`, `yesterday`, and `YYYY-MM-DD`, or explicit timestamps. Samples are clipped to the range.
- Device filter matches device id, device name, or the aliases `local`, `this mac`, and `mac`. With no device filter, synced devices are included unless `includeSyncedDevices` is false.
- With no content filter, `totalSeconds` counts application samples only. Website samples appear in the website breakdown and never add to the total.
- With an application filter, `totalSeconds` counts matching application samples. Matching is case-insensitive against bundle identifier or application name.
- With a website filter, `totalSeconds` counts matching website samples only. A filter accepts a domain, subdomain, or URL. `github.com` matches `github.com` and `gist.github.com`, but not `notgithub.com`.
- With both filters, `totalSeconds` is the union. Website samples whose browser bundle identifier is a selected application are excluded from the total and from the website breakdown, so browser time is not counted twice.
- `exceeded` is strict: total seconds must be greater than the threshold seconds.
- `certainty` is `exact` unless any counted sample is an estimate.
- JSON and snapshot dates use UTC ISO 8601.

## Protocol decisions

### HTTP API

- Default bind: `127.0.0.1:47129`. The macOS app serves the API in its own process and starts it at launch unless the user turns it off. The login agent `com.bevry.libre-screen-time.login` is embedded in the app bundle, registered with `SMAppService`, and runs `Contents/Helpers/libre-screen-time-login`, which opens the installed app with `open -g -a`. `libre-screen-time serve` remains for standalone use and uses the file access of its parent.
- Optional bearer token from `--token` or `LIBRE_SCREEN_TIME_TOKEN`.
- `GET /health` stays open. Other routes require the token when set.
- `POST /v1/check` accepts `threshold_minutes`, `threshold_seconds`, or `threshold` text, plus filters.
- `POST /mcp` handles MCP JSON-RPC on the same port.
- No CORS wildcard on data routes. OPTIONS returns CORS headers for preflight.

### MCP

- Protocol version `2025-06-18`. Stateless.
- stdio mode is newline-delimited JSON and also accepts Content-Length framing.
- Tools: `get_screen_time`, `check_screen_time`, `list_apps`, `list_websites`, `list_devices`, `get_status`.
- Tool results include text content and, for objects, `structuredContent`.

### App Intents

- Intents live in the shared package. `LibreScreenTimeIntentsPackage` is declared for dynamic linkage. `GetDevicesIntent`, `GetApplicationsIntent`, and `GetWebsitesIntent` return lists of the matching entities so Shortcuts can filter them and pass them into the `Devices`, `Applications`, and `Websites` inputs of the screen-time intents, which accept multiple devices.
- Each app target declares its own `AppShortcutsProvider`. A static package library drops the provider from `extract.actionsdata`; the app-local provider fixes that.
- Verified metadata in the built app contains: the seven actions, the three entities and queries, and auto shortcuts with phrases.
- Intents run in the app process. The macOS app and iOS app register their provider in `init`. When no provider is registered, intents read the snapshot file.
- Parameters: `Duration` time limit, optional device array, optional application array, optional website array, and include-synced boolean.

## Hard-won lessons and revisions

- **Apple's Screen Time observation API is not available to native macOS apps.** Do not try to link `DeviceActivityCenter` on macOS. Use Biome and knowledgeC.db. Evidence: macOS 27.3 SDK swiftinterface marks these types unavailable on macOS.
- **The report extension cannot export data.** Apple Developer Technical Support confirmed that report extensions run in a read-only sandbox. Do not design a Shortcuts or HTTP path that depends on report extension export. Use `activityData(filteredBy:using:)` where Data Access exists, and the threshold ladder where it does not.
- **Data Access is region-limited for customers.** The entitlement and API exist in the iOS 27 SDK, but customer installs outside the EU cannot hold `.approvedWithDataAccess`. Keep the report and ladder paths as first-class paths.
- **A provider in a static Swift package is not enough for App Shortcuts.** The first macOS build had intent actions and entities in metadata but `autoShortcuts: []`. Moving `AppShortcutsProvider` into each app target added the phrases.
- **AppIntentsPackage includedPackages warnings.** With static linkage Xcode warns that the package metadata is already included. The app targets do not need the wrapper package type.
- **knowledgeC.db is live.** Read a copy of the database with its WAL and SHM files. Do not open the live database.
- **Website usage overlaps browser application usage.** Safari time appears in both `/app/usage` and `/app/webUsage`. The default total counts applications only, and combined filters exclude website samples whose browser is a selected application.
- **Biome remote device folders include deleted-only devices.** List only remote folders that contain a written record.
- **Request only two folders, not all-files Full Disk Access.** A probe app signed with the Bevry identity was refused on Biome and knowledgeC paths with EPERM. The macOS 27 TCC log showed `kTCCServiceSystemPolicyPrivateFolders`. On macOS 27.3, the Full Disk Access deep link is retired and folder-scoped grants live in Files & Folders. Libre Screen Time 0.3.1 asks for `~/Library/Biome` and `~/Library/Application Support/Knowledge` only. Requesting the `~/Library/Biome` parent avoids a second grant for sync metadata and keeps the folder list short.
- **Open Files & Folders, then poll for the grant.** The app opens `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders` and probes both folders, but macOS does not prefill folders or trigger the folder prompt from an app, and denied private-folder probes are not stored as TCC records. The permissions card walks through adding the app with + > Choose App… if needed (Copy App Path and Command-Shift-G), clicking the info button and +, and pasting each folder path copied from its clickable folder row. The app polls the folder probes every 1.5 seconds while access is missing and refreshes automatically when the grant appears, so no relaunch is needed. The info sheet also lists grants for other apps' data containers from `SystemPolicyAppDataDetailed`. A stale record for an unrelated app can appear there after earlier builds or tests; `scripts/install.sh` resets `SystemPolicyAppDataDetailed` and `SystemPolicyAppData` for `com.bevry.libre-screen-time` so only folder grants remain.
- **The app process must hold the TCC identity.** A LaunchAgent that runs the bare helper binary inside the app bundle would get the helper's own TCC identity and need its own grant. The embedded login agent is registered with `SMAppService` and runs a launcher helper that opens the app through LaunchServices. The app hosts the HTTP API and MCP endpoint in process. The CLI and stdio MCP server call the app API through `APIClient` when it runs, so the terminal needs no file access.
- **The login agent must be embedded and registered with SMAppService.** A legacy plist in `~/Library/LaunchAgents` that ran `/usr/bin/open` was listed in Login Items as `open` with no app icon. A self-signed app also cannot satisfy the team-identifier match required by `AssociatedBundleIdentifiers`. Embedding the plist in the app bundle and registering `SMAppService.agent(plistName:)` attributes the row to Libre Screen Time.
- **Free Personal Teams cannot sign Family Controls or App Groups.** Apple marks Family Controls unavailable to Personal Teams, and the Personal Team provisioning profile rejected `com.apple.security.application-groups`. A free-account sideload build therefore uses empty Debug sideload entitlements. It runs the app shell and explains the missing entitlement. The Release configuration adds `com.apple.developer.family-controls` and App Groups for paid teams. TestFlight and App Store builds are out of scope. Device builds also need Developer Mode enabled on the iPhone, and a concrete device destination so `xcodebuild` can register the device with the team. A generic destination reports that the team has no devices.
- **Report extension Info.plist needs NSExtension.** The iOS installer rejected the report extension with "does not define an NSExtension dictionary". Adding `NSExtension` with `NSExtensionPointIdentifier` and `NSExtensionAttributes.DeviceActivityReportExtension.ContextIdentifiers` fixed installation. Do not add `NSExtensionPrincipalClass`; the extension point rejects it.
- **Free Personal Teams also cannot sign App Groups.** After device registration succeeded, the Personal Team profile rejected `com.apple.security.application-groups`, so Debug sideload entitlements are empty. Screen Time features stay in the Release configuration.
- **Device builds need a concrete destination.** With `-destination 'generic/platform=iOS'`, xcodebuild reported that the team had no devices. A concrete paired device destination with `-allowProvisioningDeviceRegistration` registered the iPhone and produced profiles.
- **First free-team launch needs device trust.** After install, iOS rejected the first launch until the Apple Development certificate is trusted in Settings > General > VPN & Device Management on the iPhone. That page is separate from the top-level Settings > VPN row, which lists VPN configurations only. Trust requires an Allow & Restart flow. After trust, the free-team build launched and ran on the iPhone.
- **Data Access is an opt-in EU capability.** `com.apple.developer.family-controls.app-and-website-usage` is not in the default entitlements files. The code path remains for builds that add the entitlement and hold `.approvedWithDataAccess`.
- **The Dorothy environment breaks iOS links.** `LIBRARY_PATH` and `LDFLAGS` point at MacOSX SDK libraries, so the iOS linker picks `libobjc.A.tbd` from the macOS SDK. Unset `LIBRARY_PATH`, `LDFLAGS`, `CPPFLAGS`, `CGO_LDFLAGS`, and `CGO_CPPFLAGS` for iOS `xcodebuild` calls.
- **Report extension Swift 6 concurrency.** `TodayReportScene` needs `@preconcurrency` on the `DeviceActivityReportScene` conformance and `nonisolated` on `makeConfiguration` to compile under Swift 6. The extension Info.plist uses `EXAppExtensionAttributes` with `EXExtensionPointIdentifier = com.apple.deviceactivityui.report-extension`. The monitor extension uses the classic `NSExtension` dictionary.

## Decision register

| decision | reason | reopen trigger |
| --- | --- | --- |
| Support only macOS 27 and iOS 27 | The owner requested latest releases only. Data access and Swift 6 concurrency need modern SDKs. | Apple ships a breaking Screen Time change or the owner asks for older support. |
| Pure Swift, zero third-party Swift dependencies | The owner requested pure Swift. SQLite3, Network, and AppIntents are system frameworks. | A needed capability is impossible without a package. |
| Local totals count applications; websites are a breakdown | Website usage duplicates browser application usage. | Apple changes Screen Time semantics or a user selects websites explicitly. |
| macOS reads Biome first and knowledgeC.db second | Biome covers more history and matches knowledgeC within a small margin. knowledgeC supplies website usage. | Biome format changes or knowledgeC becomes unreadable. |
| Synced device usage from Biome App.InFocus remote | It is the only local source for synced iPhone application usage on macOS. | Apple exposes a supported multi-device Screen Time API on macOS. |
| Unclosed foreground spells cap at 30 minutes | Biome cuts spells and sync can lose stop events. A cap prevents multi-hour inflation. | Measurements show a better bound. |
| iOS keeps report, ladder, and Data Access paths | Each path covers a different region and entitlement state. | Apple opens Data Access to all regions or changes report extension isolation. |
| Default iOS ladder step is 5 minutes | The published threshold technique uses 5-minute steps. Finer steps add events. | Device testing shows 1-minute steps work well. |
| App-local AppShortcutsProvider | Static package linkage drops the provider from metadata. | Xcode extracts package providers automatically. |
| HTTP binds loopback on macOS and requires opt-in on iOS | Local agents need no auth on loopback, and the phone server crosses the local network. | A remote access requirement appears. |
| Bundle identifiers use `com.bevry.libre-screen-time` | Bevry project naming convention, renamed from Open Screen Time in 0.2.0. | The owner changes the identity. |
| Files & Folders grants for two folders | Apple's folder picker matches the exact folders the app reads. All-files access is broader than needed. | Apple exposes a scoped Screen Time API on macOS. |
| App process serves HTTP API and MCP | Only the app bundle holds folder grants; a helper LaunchAgent would need its own grant. | A background service can inherit the app identity. |
| Login LaunchAgent embedded in the app bundle and registered with SMAppService | Login Items attributes the agent to Libre Screen Time with its icon; a legacy `~/Library/LaunchAgents` plist running `/usr/bin/open` appeared as `open`, and a self-signed identity cannot satisfy `AssociatedBundleIdentifiers` team matching. | An Apple-signed identity or a different launch-at-login mechanism is adopted. |
| CLI and stdio MCP use the app API first | The terminal needs no file access. Direct reads stay available for development. | A standalone CLI becomes the primary workflow. |
| Debug sideload entitlements vs Release Family Controls | Free Personal Teams cannot sign Family Controls; paid teams can. | The owner buys a paid membership and wants Release as the default. |
| No App Store or TestFlight build steps | The owner uses free-account sideloading. TestFlight needs a paid membership. | The owner changes distribution plans. |
| Bonjour + app-layer encrypted HTTP for Mac to iPhone sync | Pure Swift, zero dependencies, works with a free Personal Team, and encrypts Screen Time content on public Wi-Fi without TLS certificate setup. | Remote off-LAN sync becomes required, or Apple provides a scoped local sync API. |
| X25519 + HKDF + AES-GCM with single-use pairing code | Authenticates both sides of pairing and gives forward-secret-style per-pair keys with replay protection. CryptoKit only. | A formal audit finds a flaw in the handshake or the code is too weak for the threat model. |
| Sync server on port 47130 with only sync routes | Keeps the general API on loopback and limits LAN exposure to encrypted endpoints. | The APIs merge behind one listener. |
| Synced Mac data used when iPhone has no own data | Makes the free-team app useful without Family Controls. | Paid builds gain a merged multi-device view. |
| Retention setting in `retention.json` synced inside encrypted pull payloads | Keeps the three sync routes unchanged and gives two-way last-write-wins sync between Mac and iPhone. | Per-device settings, push sync, or a third sync peer is needed. |
| Device colours are persisted per device and seeded from legacy hashes on existing installs | Existing devices keep their colours; new devices avoid red and conflicting neighbours with a CIE76 Lab distance threshold, and blue only falls back after non-blue swatches | The colour persistence format or palette changes |
| macOS always shows both day-cell units; iOS collapses the whole grid when any day lacks both units or cannot fit | Wide Mac cells need consistent hours and minutes while narrow iOS cells switch together to avoid mixed formats | Cell typography or layout changes |
| Month heatmap calendar replaces the Day/Week picker with red opacity-stepped cells | Screen Time is a warning signal, so red intensity communicates danger at a glance; day, week, and month filters share one control. | A multi-week trend chart becomes a requirement. |
| Mac source selection between Biome and knowledgeC is per calendar day | A multi-day week or month query must not drop knowledgeC-only days when Biome has records on another day of the same week. | A source exposes a reliable unified range API. |
| Website usage capped per visit and clipped to browser foreground | Stale open knowledgeC webUsage rows produced impossible 160-hour visits; clipping keeps website totals within browser usage. | A source exposes reliable visit end events. |


## Consumer README reference moved to DESIGN

### macOS Files & Folders grant reference

Libre Screen Time reads Screen Time from two folders only. Grant these folders in System Settings > Privacy & Security > Files & Folders. Do not grant Full Disk Access or all-files access.

- `~/Library/Biome` — application usage, synced device usage, and synced device metadata from Screen Time. This parent folder covers the Biome streams and sync database, so no separate subfolder grant is needed.
- `~/Library/Application Support/Knowledge` — website usage from `knowledgeC.db`.

Grant the folders on macOS 27.3 or later:

1. Click **Open Files & Folders** in the Libre Screen Time dashboard, or open System Settings > Privacy & Security > Files & Folders.
2. Find Libre Screen Time.app in the list. If it is not listed or under **+** > **Recently Requested**, click **+** below the list, choose **Choose App…**, press Command-Shift-G, paste the app path from **Copy App Path**, press Return, and select Libre Screen Time.app. Quit and reopen System Settings if the list looks stale.
3. Click the info button beside Libre Screen Time.app, then click **+** to open the folder picker.
4. In the folder picker press Command-Shift-G, paste a folder path copied by clicking that folder row in the dashboard, press Return, and click Add. Repeat for the other folder.
5. Click **Done**. The app polls for the grants and fills the report without a relaunch.

The Full Disk Access deep link is retired in macOS 27.3, and apps are no longer pre-added to Full Disk Access or Files & Folders just by trying to read a protected path: denied private-folder probes are not stored as TCC records and do not create a **Recently Requested** entry. macOS also has no API to prefill folders or trigger the folder prompt from an app. Files & Folders is the supported pane for folder-scoped grants. Edit folder grants later from the info button beside the app in Files & Folders.

If an older build left a stale entry such as another app under **Access to Protected Folders** in the info sheet, reset `SystemPolicyAppDataDetailed` and `SystemPolicyAppData` for `com.bevry.libre-screen-time` with `tccutil`, then reopen System Settings. Libre Screen Time needs only the two folder grants above.

Do not grant access to a terminal or to an agent host. The app bundle holds the folder grants. The app serves the HTTP API and MCP endpoint in its own process. The CLI uses the app API when the app is running, so the terminal needs no file access.

### macOS quick start and login agent

1. Build and install the app, CLI, and login agent with `scripts/install.sh --build`.
2. Grant the two folders to `Libre Screen Time.app` in System Settings > Privacy & Security > Files & Folders as described above.
3. Relaunch the app and verify the CLI with `libre-screen-time status` and `libre-screen-time today`.
4. Check the HTTP API with `curl 'http://127.0.0.1:47129/v1/usage?date=today&format=text'`.

The embedded login agent, registered with ServiceManagement, opens the app at login with `open -g`. The app starts the HTTP API and MCP endpoint automatically. Disable the server in the app's Automation section if you do not want it.

### Apple Shortcuts intents reference

| intent | result | use |
| --- | --- | --- |
| Get Devices | device entities | List devices to filter and pass into Check/Get Screen Time |
| Get Applications | application entities | List applications to filter and pass into Check/Get Screen Time |
| Get Websites | website entities | List websites to filter and pass into Check/Get Screen Time |
| Check Screen Time | boolean | Check whether Screen Time today is more than a time limit |
| Get Screen Time | integer minutes | Get the total for today in minutes |
| Get Screen Time Summary | text | Get a readable summary of today |
| Refresh Screen Time Sync | text | Pull the latest encrypted snapshot from paired Macs on iPhone, or refresh the local snapshot on Mac |

Filter options:

- **Time Limit** (Check only): a duration such as 2 hours or 90 minutes. The check is strictly greater than the limit.
- **Devices**: selected devices, or empty for all devices.
- **Applications**: selected applications, or empty for all applications.
- **Websites**: selected websites or domains, or empty for no website filter.
- **Include Synced Devices**: include usage synced from other devices on the same Apple Account.

Use **Get Devices**, **Get Applications**, or **Get Websites**, apply a Shortcuts **Filter** or **Choose from List**, and pass the result into the matching input of Check Screen Time, Get Screen Time, or Get Screen Time Summary.

Example Shortcut:

1. Add **Check Screen Time** and set Time Limit to 2 hours.
2. Add an **If** action that tests the result.
3. If the result is true, turn on a Focus mode or show a notification.

On macOS, the intents read exact local data and synced device data. On iOS, the intents read exact data when Data Access is active. Without Data Access, the intents answer from the DeviceActivity threshold ladder, or from synced Mac snapshots when a Mac is paired. The threshold ladder is an estimate with a configurable step, 5 minutes by default. See [docs/shortcuts.md](docs/shortcuts.md) and [docs/ios.md](docs/ios.md).

### Mac to iPhone sync pairing reference

1. In the Mac app's **iPhone Sync** section, keep **Sync with iPhone over Bonjour (encrypted)** on. The Mac advertises `_libre-screen-time._tcp` on port 47130. Approve the macOS Local Network prompt if it appears.
2. On the iPhone, open the **Mac Sync** tab, tap **Find Macs**, then **Pair** beside the Mac. The Mac opens a **Pair with iPhone** window with a single-use 6-digit code valid for 10 minutes. Enter the code on the iPhone. You can also click **Show Pairing Code** in the Mac app first. If Bonjour is blocked, use **Pair Manually** with the Mac address, port 47130, and the code.
3. After pairing, the Mac moves from the discovered list into **Paired Macs** on the iPhone. The iPhone pulls an encrypted snapshot of the active retention window (Unlimited by default). The Usage tab shows the synced Mac data, and App Intents and the HTTP API answer from it.
4. Refresh from the **Mac Sync** tab or with the **Refresh Screen Time Sync** App Intent (also an App Shortcut phrase).

Encryption: pairing and sync use X25519 key agreement and AES-GCM with per-request nonces, authenticated additional data, timestamps, and replay rejection. The Mac sync server serves only `/v1/sync/info`, `/v1/sync/pair`, and `/v1/sync/pull`; `GET /v1/sync/info?requestPairing=1` asks the Mac app to show its pairing window without returning the code, and Screen Time data never crosses the network in plaintext. The pairing code is single-use and expires after 10 minutes. Bonjour exposes the service name on the local network, and public Wi-Fi users can see that encrypted sync traffic exists.

Limits: the Mac app must run, and both devices must reach each other on the same LAN (or use the manual address). Sync runs when the iPhone app refreshes in the foreground or when the Refresh Screen Time Sync intent runs. Shortcuts use the last synced snapshot and show its sync time. Paired iPhone data in the Mac snapshot is included as a synced device.

### CLI reference

```sh
libre-screen-time today
libre-screen-time today --device "My iPhone"
libre-screen-time today --app com.apple.Safari --json
libre-screen-time today --website github.com
libre-screen-time check --over 2h
libre-screen-time check --minutes 90 --app Safari --exit-code
libre-screen-time apps --date yesterday
libre-screen-time websites --date 2026-12-18
libre-screen-time devices
libre-screen-time status
libre-screen-time serve --port 47129
libre-screen-time mcp
```

The CLI tries the running app at `http://127.0.0.1:47129` first. If the app is not running, the CLI reads local files directly and uses the file access of its parent process. Use `--direct` to force a direct read. Read [docs/cli.md](docs/cli.md) for all commands and options.

### MCP server reference

Use the HTTP MCP endpoint while the app runs at `http://127.0.0.1:47129/mcp`, or start the stdio server with `libre-screen-time mcp`. When the app runs, the stdio server proxies to the app API and needs no terminal file access.

Example MCP client configuration:

```json
{
  "mcpServers": {
    "libre-screen-time": {
      "command": "/Users/you/.local/bin/libre-screen-time",
      "args": ["mcp"]
    }
  }
}
```

Tools: `get_screen_time`, `check_screen_time`, `list_apps`, `list_websites`, `list_devices`, `get_status`. Read [docs/mcp.md](docs/mcp.md).

### HTTP API reference

The app serves the HTTP API on `127.0.0.1:47129` by default. Change the port or token in the app's Automation section. A standalone server is also available with `libre-screen-time serve --host 127.0.0.1 --port 47129`; that process uses the file access of its parent.

```sh
curl 'http://127.0.0.1:47129/v1/usage?date=today'
curl 'http://127.0.0.1:47129/v1/check?threshold_minutes=120'
curl -X POST 'http://127.0.0.1:47129/v1/check' -H 'Content-Type: application/json' \
  -d '{"threshold_minutes": 120, "applications": ["com.apple.Safari"], "include_synced": false}'
curl 'http://127.0.0.1:47129/v1/devices'
curl 'http://127.0.0.1:47129/v1/status'
```

Read [docs/http-api.md](docs/http-api.md) for routes, parameters, and response shapes.

### Screen Time counting reference

- With no content filter, the total counts applications only. Website usage is a breakdown of browser activity and does not add to the total.
- With an application filter, the total counts matching application usage.
- With a website filter, the total counts matching website usage only.
- With both filters, the total is the union. Website usage inside a selected browser application is not counted twice.
- Device filters apply to all queries. Application filters match bundle identifiers or application names. Website filters match domains, subdomains, and URLs.

### iOS app targets and build modes

The iOS app has three targets: `Libre Screen Time`, `LibreScreenTimeReport`, and `LibreScreenTimeMonitor`. It has three tabs: Usage, Mac Sync, and Settings.

Apple rules from the Screen Time frameworks:

- Screen Time APIs on iPhone need the `com.apple.developer.family-controls` entitlement.
- Free Personal Teams cannot sign Family Controls. Xcode reports a signing error when a build requests it.
- TestFlight and App Store builds need the paid Apple Developer Program. This project does not target App Store builds.

Build modes:

| command | configuration | entitlements | use |
| --- | --- | --- | --- |
| `scripts/build-ios.sh` | Debug | none, unsigned | Simulator compile check |
| `scripts/build-ios.sh --device` | Debug | none | Free Personal Team sideload. Runs the app shell, Mac Sync, settings, App Intents, and HTTP API. Shows synced Mac Screen Time data. iPhone's own Screen Time data needs Family Controls. |
| `scripts/build-ios.sh --family-controls` | Release | Family Controls and App Group | Paid team sideload with Screen Time report, threshold ladder, and intents |

For device builds, enable Developer Mode on the iPhone first: Settings > Privacy & Security > Developer Mode. Then connect the iPhone, trust the computer, and run one of the device commands. Add `--install` to install and launch on the connected iPhone. For a free Personal Team build, open Settings > General > VPN & Device Management on the iPhone (not the top-level Settings > VPN row), select the Apple Development certificate, and tap Trust before the first launch.

Read [docs/ios.md](docs/ios.md) and [docs/permissions.md](docs/permissions.md).

### Development workflow and layout

- `swift test` runs the core test suite.
- `scripts/build-cli.sh` builds the CLI.
- `scripts/build-macos.sh` builds and signs the macOS app, helper CLI, and login launcher, and embeds the login LaunchAgent.
- `scripts/build-ios.sh` builds the iOS app and extensions.
- `scripts/install.sh` installs the app and CLI and registers the embedded login agent.
- `scripts/uninstall.sh` unregisters the login agent and removes the app and CLI. Add `--purge` to remove preferences, caches, and logs.

Layout:

- `Sources/LibreScreenTimeCore`: models, query engine, macOS data providers, folder permission checks, snapshot store, HTTP router, server, API client, MCP handler, App Intents.
- `Sources/LibreScreenTimeCLI`: the `libre-screen-time` command-line tool.
- `Apps/MacOS`: macOS menu-bar app and dashboard.
- `Apps/IOS`: iOS app, report extension, monitor extension, entitlements.
- `Apps/Shared`: shared DeviceActivity report context, threshold ladder, device colour/visual helpers and colour swatch picker, and calendar month label/divider views used by the app targets.
- `project.yml`: XcodeGen project definition. Run `xcodegen generate` after adding files.
- `DESIGN.md`: architecture, data source facts, decisions, and open items.
- `docs/`: CLI, MCP, HTTP API, Shortcuts, permissions, and iOS guides.

Read DESIGN.md before changing a data source or a usage rule.

## Open items

- Verify the 0.5.0 free Personal Team sideload shell and synced dashboard interactions on the connected iPhone. Queued for the owner.
- Decide on paid Apple Developer Program membership for Screen Time data on iPhone. Family Controls is not available to Personal Teams. Queued for the owner.
- Verify the Release Family Controls build, report rendering, threshold callback recording, and intent results on a physical iPhone after a paid team is available.
- Verify Data Access on an EU device or Apple-provided development profile. It also needs the opt-in `com.apple.developer.family-controls.app-and-website-usage` entitlement.
- Third-party iOS application names on macOS. Unknown bundle identifiers display as the identifier.
- Threshold ladder event count and registration time at 1-minute and 5-minute steps on device.
- Verify Mac Sync on the physical iPhone over Bonjour and on public Wi-Fi with a paired Mac. Automated tests cover crypto, replay, pairing, server routes, and NWConnection transport against a real local HTTPServer.
- Consider merging synced Mac data into paid iPhone builds alongside own Screen Time data without double counting synced iPhone rows.
- Optional: a config file for the standalone server port and token.
