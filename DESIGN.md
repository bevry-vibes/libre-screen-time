Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>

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
  - query engine: `UsageAnalytics` applies time clipping, device filters, content filters, aggregation, and threshold checks;
  - formats: SEGB v2 reader, minimal protobuf decoder, Apple time conversion, text formatting;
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
- Dashboard bars: each device gets a persistent colour from a hash of its device ID. Application and website bars are stacked by device using per-item device seconds. Clicking device rows toggles a multi-device filter that recalculates bar values, ordering, and totals to the selected devices. Hovering a device row for 2 seconds starts preview mode for that device, highlighting its segments, dimming others, and adapting totals while leaving bar values unchanged; while preview mode is active, moving across other device rows switches the preview immediately, and leaving the device rows ends it. Hovering time bars does nothing. Clicking selected devices clears the filter. Device rows sit flush against their dividers and the active tint spans the full row.
- Application names: AppNameCatalog.australianTopApps covers the top 100 free and top 100 paid Australian App Store apps. AppNameCatalog.commonAppNames covers common Apple system and service bundle identifiers, cross-platform Mac/iPhone/tvOS apps, and developer identifiers. MacUsageService also scans installed Mac apps (skipping empty display names and preferring catalogue names) so local names resolve from Info.plist when available. UsageAnalytics resolves blank or raw-identifier sample names through the catalogue. Truly unknown bundle identifiers display as the bundle identifier. Website visits from knowledgeC are capped at 6 hours and clipped to matching browser foreground intervals per device.

## Data sources on iOS

The iOS app uses Apple's Screen Time frameworks. Three paths exist.

### 1. DeviceActivityReport extension (all regions)

- The app embeds `DeviceActivityReport(.today, filter:)` with an hourly segment filter for today.
- The extension receives `DeviceActivityResults<DeviceActivityData>` and computes the total, top applications, and top websites.
- Apple isolates report extensions in a read-only sandbox. Values cannot be exported to the app, the App Group, or the network. The report is display-only.
- Without Data Access, application and placeholder names are limited to `localizedDisplayName` when Apple provides it.

### 2. DeviceActivityData data access (iOS 26.4+, EU customers)

- `DeviceActivityData.activityData(filteredBy:using:)` returns `DeviceActivityData` directly in the app process.
- It needs the `com.apple.developer.family-controls.app-and-website-usage` entitlement and authorization status `.approvedWithDataAccess`.
- Apple limits customer installs to devices in the EU signed in with an EU Apple Account. Development and testing can use it in other regions with an Apple-provided provisioning profile.
- Only one app per device can hold `.approvedWithDataAccess`. When another app takes it, the status resets to `.notDetermined`.
- The app converts hourly segments into `UsageSample` values with real bundle identifiers, display names, and web domains. It writes an App Group snapshot. App Intents and the HTTP API then serve exact reports with device, application, and website filters.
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
- **Month heatmap calendar:** both macOS and iOS drop the separate Day / Week picker in favour of a continuously scrollable vertical calendar of unique weeks across available data. The timeline is bounded to the week containing the earliest available sample through the week containing the current day: no padding weeks before or after available data are rendered, and the scroll viewport shrinks when all available weeks fit, preventing scrolling beyond available data. A small internal grid inset keeps selection rings on edge rows fully visible without adding scrollable empty weeks. Rows use one pass of daily buckets from the timeline sample set, with red heatmap cells using stepped red opacities and shades; week-number cells are heatmapped separately by weekly total and contain both the week number and its total. Text on heatmap cells uses primary contrast colour rather than blue on red. Unselected day and week cells are never dimmed or faded based on the active month or selection; only the blue selection ring marks the selected day or week, and disabled dates outside the available range keep their disabled state. A new column left of the week numbers spells the month name vertically (for example D E C E M B E R), falling back to a rotated single-line month name when a partial month block is too short for stacked letters; clicking or tapping a month label selects that month's totals and centers its block, and only the active month filter's label block gets a blue outline, while day/week filters show no blue month outline and inactive labels have no background or border. Month day and week cells have no month outline (selected day/week rings and month navigation stay blue). The current day is selected by default (day totals). Clicking a day selects that day, clicking a week number selects that week (weekly total, daily average, seven-day chart with a dashed daily average line, and aggregated lists), and clicking the selected day or week again selects month totals. Previous/next month arrows animate the scroll to center that month's owned week block, and when month totals are already active they also select that month (needed when all available weeks fit on screen); scrolling never changes a day/week filter, and while month totals are active manual scrolling selects the majority visible month once another month has more visible week weight. Week number cells belong to their majority-owned month block, so selecting a boundary week keeps its month context consistent. Today scrolls to and selects the current day. Calendar weeks, week numbers, timeline day buckets, month blocks, month labels, and the vertical month name live in Core (`UsageCalendar`, `UsageCalendarTimeline`, `UsageCalendarMonthBlock`, `UsageMonthReport`). Device colours remain persistent for per-device segments, while unsegmented progress bars use red. macOS and the iPhone synced dashboard use the same calendar; the macOS menu bar always shows today.
- **Retention enforcement:** `MacUsageService.collect(in:)` clamps every read interval to the retention cutoff, so Biome file discovery, knowledgeC SQL, website reads, snapshots, suggestions, CLI/HTTP/MCP direct queries, and Mac-to-iPhone sync never fetch usage before the cutoff. Mac source selection between Biome and knowledgeC is per calendar day so a multi-day week or month query cannot lose knowledgeC-only days when Biome covers another day of the same week. iOS clamps local `IOSUsageRuntime` queries and report-extension week intervals, and `SyncedMacStore.combinedSnapshot(policy:)` plus `pruneSnapshots(policy:)` filter and remove samples older than the cutoff on the iPhone. The retention picker lives in macOS History Retention and iOS Settings > History Retention.
- **Device alias sync:** the Mac includes its `deviceAliases` map (including the local Mac alias keyed by its synced `mac-<prefix>` id) in `SyncSnapshotPayload`. `SyncedMacStore.combinedSnapshot` applies the latest aliases to devices and sample names, so renamed devices appear on the iPhone with the next encrypted pull. The iPhone triggers a background refresh when it becomes active.
- **Application names:** `AppNameCatalog.commonAppNames` covers common macOS, iOS, tvOS, system service, Australian App Store, and developer bundle identifiers; `AppNameCatalog.builtInName` resolves them. `UsageAnalytics.report` falls back to the catalog when a sample has no name or a raw bundle identifier, and `MacUsageService.installedApplications` skips empty display names and prefers the catalog's friendly name.
- **Website usage sanity:** `KnowledgeCProvider.webSamples` caps each visit at 6 hours (matching Biome), and `MacUsageService` clips website samples to matching browser foreground intervals per device. This keeps stale open web-usage rows from inflating website totals beyond browser usage.
- **iOS refresh responsiveness:** `MacSyncController` runs discovery, encrypted pulls, snapshot writes, retention sync, and pruning in detached background work; `SyncedUsageModel` computes month and selected reports off the main actor and recomputes selection from cached snapshots. The iOS calendar stays interactive while a sync is in progress, and taps made during a background reload are preserved rather than overwritten by the completed reload.
- **macOS window and hiding devices:** the macOS window uses a floating Liquid Glass capsule tab bar at the bottom of the window with Usage, Mac Sync, and Settings tabs mirroring the iOS tabs, leaving the titlebar for the window title and refresh control, with compact top padding below the titlebar. The main scroll view uses overlay scrollers so switching between days and weeks never shifts the layout when the scrollbar appears or disappears. Usage holds the calendar, summary, device rows, and charts; with enough width, Applications and Websites render side by side in two equal panes (Applications left, Websites right), falling back to stacked sections on narrow windows. Mac Sync holds the iPhone pairing and sync controls; Settings holds History Retention, Hidden Devices, Automation, and Sources. The menu bar menu shows only today's total plus actions. Right-clicking a device row offers Hide, which persists the device ID in `hidden-devices.json` (0600). `MacUsageService` excludes hidden device samples and devices from reports, snapshots, API/CLI answers, and suggestions while retaining all devices for the Settings Hidden Devices list and Unhide action.
- **iOS dashboard:** the iOS Usage tab uses the same card, summary, device, and bar layout as the macOS dashboard for the synced snapshot. The summary card shows the filtered total, estimate badge, active filter caption, refresh button, last sync time, and encryption note. Device rows use the shared persistent colour hash (`Apps/Shared/DeviceVisualStyle.swift`) and platform symbols, and tapping a device toggles multi-device filtering. Swiping a device row left reveals a red Hide action and a full swipe hides the device; Settings lists hidden devices with an Unhide button, backed by `hidden-devices.json`. Applications and websites render stacked device-coloured bars and recompute ordering, bar maxima, and totals for the selected devices; they sit side by side in equal panes when width supports two 300-point columns and otherwise stack vertically, and sections with no matching items after filtering are hidden. The iOS page uses custom page headers with hidden navigation bars, grouped cards, and compact status cards so the synced data is first on the Usage tab. The report extension view uses the same typography and bar geometry for local Screen Time reports.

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

- Default bind: `127.0.0.1:47129`. The macOS app serves the API in its own process and starts it at launch unless the user turns it off. The login agent `com.bevry.libre-screen-time.login` runs `/usr/bin/open -g -a` for the installed app. `libre-screen-time serve` remains for standalone use and uses the file access of its parent.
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
- **Data Access is region-limited for customers.** The entitlement and API exist in the iOS 26.4+ SDK, but customer installs outside the EU cannot hold `.approvedWithDataAccess`. Keep the report and ladder paths as first-class paths.
- **A provider in a static Swift package is not enough for App Shortcuts.** The first macOS build had intent actions and entities in metadata but `autoShortcuts: []`. Moving `AppShortcutsProvider` into each app target added the phrases.
- **AppIntentsPackage includedPackages warnings.** With static linkage Xcode warns that the package metadata is already included. The app targets do not need the wrapper package type.
- **knowledgeC.db is live.** Read a copy of the database with its WAL and SHM files. Do not open the live database.
- **Website usage overlaps browser application usage.** Safari time appears in both `/app/usage` and `/app/webUsage`. The default total counts applications only, and combined filters exclude website samples whose browser is a selected application.
- **Biome remote device folders include deleted-only devices.** List only remote folders that contain a written record.
- **Request only two folders, not all-files Full Disk Access.** A probe app signed with the Bevry identity was refused on Biome and knowledgeC paths with EPERM. The macOS 27 TCC log showed `kTCCServiceSystemPolicyPrivateFolders`. On macOS 27.3, the Full Disk Access deep link is retired and folder-scoped grants live in Files & Folders. Libre Screen Time 0.3.1 asks for `~/Library/Biome` and `~/Library/Application Support/Knowledge` only. Requesting the `~/Library/Biome` parent avoids a second grant for sync metadata and keeps the folder list short.
- **Open Files & Folders, then poll for the grant.** The app opens `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders` and probes both folders, but macOS does not prefill folders or trigger the folder prompt from an app, and denied private-folder probes are not stored as TCC records. The permissions card walks through adding the app with + > Choose App… if needed (Copy App Path and Command-Shift-G), clicking the info button and +, and pasting each folder path copied from its clickable folder row. The app polls the folder probes every 1.5 seconds while access is missing and refreshes automatically when the grant appears, so no relaunch is needed. The info sheet also lists grants for other apps' data containers from `SystemPolicyAppDataDetailed`. A stale record for an unrelated app can appear there after earlier builds or tests; `scripts/install.sh` resets `SystemPolicyAppDataDetailed` and `SystemPolicyAppData` for `com.bevry.libre-screen-time` so only folder grants remain.
- **The app process must hold the TCC identity.** A LaunchAgent that runs the bare helper binary inside the app bundle would get the helper's own TCC identity and need its own grant. The login agent now opens the app through LaunchServices. The app hosts the HTTP API and MCP endpoint in process. The CLI and stdio MCP server call the app API through `APIClient` when it runs, so the terminal needs no file access.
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
| Support only macOS 27 and iOS 27 | The owner requested latest releases only. iOS 26.4+ data access and Swift 6 concurrency need modern SDKs. | Apple ships a breaking Screen Time change or the owner asks for older support. |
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
| CLI and stdio MCP use the app API first | The terminal needs no file access. Direct reads stay available for development. | A standalone CLI becomes the primary workflow. |
| Debug sideload entitlements vs Release Family Controls | Free Personal Teams cannot sign Family Controls; paid teams can. | The owner buys a paid membership and wants Release as the default. |
| No App Store or TestFlight build steps | The owner uses free-account sideloading. TestFlight needs a paid membership. | The owner changes distribution plans. |
| Bonjour + app-layer encrypted HTTP for Mac to iPhone sync | Pure Swift, zero dependencies, works with a free Personal Team, and encrypts Screen Time content on public Wi-Fi without TLS certificate setup. | Remote off-LAN sync becomes required, or Apple provides a scoped local sync API. |
| X25519 + HKDF + AES-GCM with single-use pairing code | Authenticates both sides of pairing and gives forward-secret-style per-pair keys with replay protection. CryptoKit only. | A formal audit finds a flaw in the handshake or the code is too weak for the threat model. |
| Sync server on port 47130 with only sync routes | Keeps the general API on loopback and limits LAN exposure to encrypted endpoints. | The APIs merge behind one listener. |
| Synced Mac data used when iPhone has no own data | Makes the free-team app useful without Family Controls. | Paid builds gain a merged multi-device view. |
| Retention setting in `retention.json` synced inside encrypted pull payloads | Keeps the three sync routes unchanged and gives two-way last-write-wins sync between Mac and iPhone. | Per-device settings, push sync, or a third sync peer is needed. |
| Month heatmap calendar replaces the Day/Week picker with red opacity-stepped cells | Screen Time is a warning signal, so red intensity communicates danger at a glance; day, week, and month filters share one control. | A multi-week trend chart becomes a requirement. |
| Mac source selection between Biome and knowledgeC is per calendar day | A multi-day week or month query must not drop knowledgeC-only days when Biome has records on another day of the same week. | A source exposes a reliable unified range API. |
| Website usage capped per visit and clipped to browser foreground | Stale open knowledgeC webUsage rows produced impossible 160-hour visits; clipping keeps website totals within browser usage. | A source exposes reliable visit end events. |

## Open items

- Enable Developer Mode on the connected iPhone, then run `scripts/build-ios.sh --device --install` to verify the free Personal Team sideload shell. Queued for the owner.
- Decide on paid Apple Developer Program membership for Screen Time data on iPhone. Family Controls is not available to Personal Teams. Queued for the owner.
- Verify the Release Family Controls build, report rendering, threshold callback recording, and intent results on a physical iPhone after a paid team is available.
- Verify Data Access on an EU device or Apple-provided development profile. It also needs the opt-in `com.apple.developer.family-controls.app-and-website-usage` entitlement.
- Third-party iOS application names on macOS. Unknown bundle identifiers display as the identifier.
- Threshold ladder event count and registration time at 1-minute and 5-minute steps on device.
- Verify Mac Sync on the physical iPhone over Bonjour and on public Wi-Fi with a paired Mac. Automated tests cover crypto, replay, pairing, server routes, and NWConnection transport against a real local HTTPServer.
- Consider merging synced Mac data into paid iPhone builds alongside own Screen Time data without double counting synced iPhone rows.
- Optional: a config file for the standalone server port and token.
