# iOS app

The iOS app targets iOS 27 only. It contains three targets:

- `Libre Screen Time` app
- `LibreScreenTimeReport` DeviceActivityReport extension
- `LibreScreenTimeMonitor` DeviceActivityMonitor extension

## build modes

| command | configuration | entitlements | result |
| --- | --- | --- | --- |
| `scripts/build-ios.sh` | Debug | none, unsigned | Simulator compile check |
| `scripts/build-ios.sh --device` | Debug | none | Free Personal Team sideload. Free teams cannot sign App Groups or Family Controls. The app shell runs. Screen Time data shows an entitlement explanation. |
| `scripts/build-ios.sh --family-controls` | Release | Family Controls and App Group | Paid team sideload with report, threshold ladder, and intents |
| add `--install` | same | same | Install and launch on the connected iPhone |

FamilyControls and DeviceActivity do not work on the simulator. Run the app on a physical iPhone.

## free Personal Team sideload

A free Apple Account gives Xcode a Personal Team. It can sign apps for your own devices with these limits: 7-day profiles, 3 devices, 10 App IDs, and 3 apps per device.

Apple does not allow Personal Teams to use the Family Controls capability, and the Personal Team provisioning profile does not include App Groups. A free-signed build therefore uses empty sideload entitlements and runs the app shell, settings, App Intents, and optional HTTP API, but Screen Time data is unavailable. The Today tab explains this and the settings tab shows the entitlement state. The macOS app has full Screen Time data.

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

## first run on iPhone with a Family Controls build

1. Open the app.
2. Tap **Allow Screen Time Access**. The system asks for Screen Time authorization.
3. The **Today** tab shows the Screen Time report from the report extension.
4. Open **Settings** and tap **Enable Threshold Monitoring** to enable Shortcuts threshold checks. Pick a granularity of 5, 10, 15, or 30 minutes. The default is 5 minutes.
5. Optional: enable the local HTTP API in Settings. Other devices on the same network can reach `http://<iphone-ip>:<port>/v1/usage?date=today`.

## how each path works

### Report extension

The app embeds `DeviceActivityReport(.today, filter:)`. The report extension receives `DeviceActivityResults<DeviceActivityData>` and renders the total, top applications, and top websites. Apple isolates report extensions in a read-only sandbox, so the values cannot move to the app process.

### Threshold ladder

The app schedules one daily repeating DeviceActivity activity with threshold events at each step from 5 minutes to 23 hours 55 minutes by default. Each event uses `includesPastActivity: true`. The monitor extension records the highest reached threshold in the App Group.

For all-application today checks, the app reports an estimate:

- lower bound: reached minutes
- upper bound: reached minutes plus one step
- estimate: midpoint of the bounds

Shortcuts checks compare the estimate with the limit and mark the result as an estimate.

### Data Access (optional)

When the authorization status is `.approvedWithDataAccess`, the app reads `DeviceActivityData.activityData(filteredBy:using:)` directly with hourly segments for the requested range. It writes a snapshot to the App Group for the App Intents and serves exact reports to the HTTP API with full device, application, and website filters.

Data Access rules from Apple:

- customer installs: EU devices with an EU Apple Account only
- development and testing: any region with an Apple-provided provisioning profile
- one app per device can hold the status; another app grants itself and your status resets
- the app needs `com.apple.developer.family-controls.app-and-website-usage`, which is not in the default entitlements files

Verify these links before release:

- [activityData(filteredBy:using:)](https://developer.apple.com/documentation/deviceactivity/deviceactivitydata/activitydata(filteredby:using:))
- [AuthorizationStatus.approvedWithDataAccess](https://developer.apple.com/documentation/familycontrols/authorizationstatus/approvedwithdataaccess)
- [Family Controls App and Website Usage entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.family-controls.app-and-website-usage)
