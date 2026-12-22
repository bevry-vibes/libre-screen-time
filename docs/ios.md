# iOS app

The iOS app targets iOS 27 only. It contains three targets:

- `Libre Screen Time` app
- `LibreScreenTimeReport` DeviceActivityReport extension
- `LibreScreenTimeMonitor` DeviceActivityMonitor extension

## build modes

| command | configuration | entitlements | result |
| --- | --- | --- | --- |
| `scripts/build-ios.sh` | Debug | none, unsigned | Simulator compile check |
| `scripts/build-ios.sh --device` | Debug | none | Free Personal Team sideload. Free teams cannot sign App Groups or Family Controls. Runs the app shell, Mac Sync, App Intents, and HTTP API over synced Mac data. |
| `scripts/build-ios.sh --family-controls` | Release | Family Controls and App Group | Paid team sideload with report, threshold ladder, and intents |
| add `--install` | same | same | Install and launch on the connected iPhone |

FamilyControls and DeviceActivity do not work on the simulator. Run the app on a physical iPhone.

## free Personal Team sideload

A free Apple Account gives Xcode a Personal Team. It can sign apps for your own devices with these limits: 7-day profiles, 3 devices, 10 App IDs, and 3 apps per device.

Apple does not allow Personal Teams to use the Family Controls capability, and the Personal Team provisioning profile does not include App Groups. A free-signed build therefore uses empty sideload entitlements. It runs the app shell, settings, App Intents, optional HTTP API, and Mac Sync. With Mac Sync, the iPhone shows macOS Screen Time data and answers App Intents from the encrypted synced snapshot. Without a paired Mac, Screen Time data is unavailable; the Usage tab explains this.

Steps for a free sideload:

1. Enable Developer Mode on the iPhone: Settings > Privacy & Security > Developer Mode, turn it on, and restart the phone.
2. Connect the iPhone to the Mac and trust the computer.
3. Run `scripts/build-ios.sh --device --install`.
4. On the iPhone, open Settings > General > VPN & Device Management. This is different from the top-level Settings > VPN row, which lists VPN configurations only. Under Developer App, select the Apple Development certificate, tap Trust, and allow the restart.
5. Open Libre Screen Time from the home screen. Screen Time data requires a paid team build.

The script finds the team from `DEVELOPMENT_TEAM` or the OU field of the Apple Development certificate. Use `DEVICE_ID` to choose a device.

## paid team sideload with Screen Time

For Screen Time data on iPhone, join the Apple Developer Program. Then:

1. Set `DEVELOPMENT_TEAM` to your paid team ID if it is not detected.
2. Run `scripts/build-ios.sh --family-controls --install`.
3. Or open `LibreScreenTime.xcodeproj`, select the `LibreScreenTimeIOS` target, set the team, select the Release configuration, and run on the iPhone.

The Release configuration uses `Apps/IOS/Entitlements/`:

- App: Family Controls and App Group.
- Report extension: Family Controls only.
- Monitor extension: Family Controls and App Group.

TestFlight and App Store builds are not required for sideloading. If you later want TestFlight, request Family Controls distribution approval for the app and both extensions at [Family Controls distribution](https://developer.apple.com/contact/request/family-controls-distribution).

## Mac Sync on the iPhone

The **Mac Sync** tab pairs the iPhone with the Libre Screen Time Mac app and pulls encrypted Screen Time snapshots over the local network.

Pairing steps:

1. On the Mac, open Libre Screen Time and find the **iPhone Sync** section. Keep the sync toggle on. You can also click **Show Pairing Code** there.
2. On the iPhone, open **Mac Sync** and tap **Find Macs**. Grant Local Network permission when iOS asks.
3. Tap **Pair** beside the Mac. The Mac opens a **Pair with iPhone** window with a 6-digit code valid for 10 minutes, and the iPhone asks for the code. Enter the code on the iPhone. The code works once.
4. After pairing, the Mac leaves the discovered list and appears under **Paired Macs** on the iPhone. The iPhone pulls the retained history (Unlimited by default) and shows a scrollable month red heatmap calendar in the Usage tab, with heatmapped week-number cells that include weekly totals; Day cells show both hours and minutes (for example `8h 22m`, `7h 0m`, `0h 32m`) only when every available day has both units and the longest full label plus a 2-point margin fits the measured day-cell width; if any available day lacks both units (including an empty, exact-hour, or under-hour day) or any full label cannot fit, all iOS day cells switch together to the single dominant unit (`8h`, `7h`, `32m`). Week cell totals always use that single dominant unit to keep the narrow week cards uncluttered. A column left of the week numbers spells the month vertically, and tapping a month name selects that month's totals (tapping the selected month again returns to today); the blue outline appears only while month totals are the active filter and includes extra bottom whitespace (capped at the next month's top border) plus extra top whitespace on the first month only so later months such as December do not extend into the previous month's whitespace. Only weeks from the earliest available sample through the current week are shown, so the calendar cannot scroll beyond available data. Unselected day and week cells are not dimmed; the blue ring alone marks the selection. Consecutive calendar months are separated by a faint grey divider along only the boundary between the months with rounded bends at its steps (no wrapping border) so boundary dates such as 30 November remain visibly November within a December-owned week. The calendar header adapts to the selection: a day shows its year month date heading (for example 2026 December 22) with a Today, Yesterday, or weekday-name pill; a week shows its year and spelled week number heading (for example 2026 Week 52) with the plain date-range pill; a month shows its year and month name heading (for example 2026 December) with the available-data range pill, and the selected total sits right after the pill. A separate averages card above the calendar shows the monthly, weekly, and daily averages centered in equal one-third columns across the available timeline, with the word "average" wrapped onto its own centered line for each label. The iOS calendar headline (heading, date pill, total, and optional estimate badge) stays on one line and scales down uniformly until it fits; the previous/next/Today buttons are shown only when the full natural-size headline fits beside them, otherwise all three are dropped together and the total is aligned to the right side of the headline row. Column headings sit closely above the calendar grid cells. Scroll between months, or use the previous/next arrows to step the active selection by one day, week, or month, move through weekday columns, or step from Weeks/Months selections into adjacent periods and scroll the target into view; manual scrolling changes the filter only while month totals are selected when another month becomes the majority visible month. Headingless device cards appear above the calendar, always showing every known device without per-card totals even when it has no usage in the selected period; each card uses its persistent device colour (new devices avoid red, prefer non-blue swatches that stay distinct from earlier colours, and use blue only as a last-resort fallback). With no active device filter every card shows a checked badge without active highlighting, selected device cards use the same blue selection border as the calendar, and selecting devices filters the heatmap and weekly totals along with the lists. The Month and Week column headings are selectable with accessibility labels "Select all visible Months" and "Select all visible Weeks": tapping selects all visible months or weeks with heading Months/Weeks and pills Nov – Dec 2026 or 2026 W48 – 52 (cross-year labels include both years). Weekday headings read "Select all Wednesdays" and equivalents; tapping selects that entire weekday column across all available dates, highlighting matching day cells and the header blue, with plural weekday heading (Wednesdays) and a semicolon-separated year-tagged date-list pill (for example 25 Nov; 2, 9, 16 Dec 2026). When that weekday column is selected its heading has no hover and tapping it again unselects the weekday column and selects the month with the majority of visible weekdays for that weekday. Tapping the selected Months or Weeks heading again returns to today. Disabled calendar controls have no hover; all selectable calendar controls have hover/accessibility labels. Tap a day for day totals, a week number for week totals with every available day of that week ringed in blue, or the selected day or week again for month totals labeled with the available data range for that month. Free-team builds show synced Mac website history only; capturing iPhone-local website usage needs the paid Family Controls Data Access entitlement. If a selection has no website data, the Websites column stays visible with a no-data message and a note that iOS websites and non-Safari websites are not yet trackable. Selection rings stay blue. Device names and colours set on the Mac sync with the snapshot; holding or force-touching a device card opens Rename, Choose Device Color, and Hide, with iPhone renames and colour choices stored as local overrides. Rename is saved inline with the keyboard Done key; choosing Rename again resets the field to the active name and starts a fresh edit.
5. If Bonjour is blocked on the network, use **Pair Manually** with the Mac IP address and port 47130 plus a code from **Show Pairing Code**.

Refresh:

- Tap **Refresh Sync** in the Mac Sync tab.
- Run the **Refresh Screen Time Sync** App Intent or the Siri phrase "Refresh my screen time sync in Libre Screen Time".

How requests use synced data:

- When the iPhone has no own Screen Time data (free-team build, or Screen Time not authorized), `report`, App Intents, and the HTTP API use the synced Mac snapshots.
- Synced Mac data covers the Mac and the devices synced to the Mac. Mac devices use ids such as `mac-<prefix>`; synced remote devices keep their ids. Device, application, and website filters work on the synced data.
- When the iPhone has its own data (paid Family Controls build with authorization), the iPhone uses its own data first and falls back to synced Mac data when an estimate is unavailable.

Encryption:

- Pairing authenticates a single-use 6-digit code with HMAC-SHA256 and exchanges X25519 public keys.
- Both sides derive a shared AES-256-GCM key with HKDF-SHA256 from the X25519 shared secret and the sorted public keys.
- Each pull request and response is sealed with AES-GCM, a fresh nonce, authenticated additional data that binds both public keys and the request id, and a timestamp window of 5 minutes. The Mac rejects replayed request ids.
- The Mac sync server serves only `/v1/sync/info`, `/v1/sync/pair`, and `/v1/sync/pull`. `GET /v1/sync/info?requestPairing=1` asks the Mac app to show its local pairing window and never returns the code. All Screen Time content is encrypted. Safe on public Wi-Fi; Bonjour still reveals the Mac service name.

Limits:

- The Mac app must run and both devices must be on the same local network, or use the manual address.
- The iPhone refreshes only when the app or the refresh intent runs. iOS background limits apply.
- The snapshot covers the Mac's retention setting (Unlimited, 3 months, 1 month, 3 weeks, 2 weeks, 1 week, 3 days, or Today). Change it in Settings > History Retention on iPhone or History Retention on macOS; the newest setting wins and syncs on the next pull. The iPhone prunes stored snapshots to match.
- Device aliases and colours set on the Mac travel inside the encrypted snapshot payload and are applied to device cards and reports on the iPhone. Colour choices made on the iPhone override synced colours locally in `local-device-colors.json`.
- Hold or force-touch a device card on the Usage tab for the Rename, Choose Device Color, and Hide menu; Choose Device Color opens a swatch popover pointing at the card. Hidden devices are listed in Settings > Hidden Devices with an Unhide button and are excluded from synced reports and totals until unhidden.
- The iPhone stores paired Mac keys and snapshots in its app container with file protection enabled.

## first run on iPhone with a Family Controls build

1. Open the app.
2. Tap **Allow Screen Time Access**. The system asks for Screen Time authorization.
3. The **Usage** tab shows the Screen Time report from the report extension.
4. Open **Settings** and tap **Enable Threshold Monitoring** to enable Shortcuts threshold checks. Pick a granularity of 5, 10, 15, or 30 minutes. The default is 5 minutes.
5. Optional: enable the local HTTP API in Settings. Other devices on the same network can reach `http://<iphone-ip>:<port>/v1/usage?date=today`.

## how each path works

### Report extension

The app embeds `DeviceActivityReport(.today, filter:)`. The report extension receives `DeviceActivityResults<DeviceActivityData>` and renders the total plus up to eight top applications and top websites. Apple isolates report extensions in a read-only sandbox, so the values cannot move to the app process.

### Threshold ladder

The app schedules one daily repeating DeviceActivity activity with threshold events at each step from 5 minutes to 23 hours 55 minutes by default. Each event uses `includesPastActivity: true`. The monitor extension records the highest reached threshold in the App Group.

For all-application today checks, the app reports an estimate:

- lower bound: reached minutes
- upper bound: reached minutes plus one step
- estimate: midpoint of the bounds

Shortcuts checks compare the estimate with the limit and mark the result as an estimate.

### Data Access (optional)

When the authorization status is `.approvedWithDataAccess`, the app reads `DeviceActivityData.activityData(filteredBy:using:)` directly, using hourly segments for ranges up to two days and daily segments for longer ranges. It writes a snapshot to the App Group for the App Intents and serves exact reports to the HTTP API with full device, application, and website filters.

Data Access rules from Apple:

- customer installs: EU devices with an EU Apple Account only
- development and testing: any region with an Apple-provided provisioning profile
- one app per device can hold the status; another app grants itself and your status resets
- the app needs `com.apple.developer.family-controls.app-and-website-usage`, which is not in the default entitlements files

Verify these links before release:

- [activityData(filteredBy:using:)](https://developer.apple.com/documentation/deviceactivity/deviceactivitydata/activitydata(filteredby:using:))
- [AuthorizationStatus.approvedWithDataAccess](https://developer.apple.com/documentation/familycontrols/authorizationstatus/approvedwithdataaccess)
- [Family Controls App and Website Usage entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.family-controls.app-and-website-usage)
