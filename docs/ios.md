# iOS app

The iOS app targets iOS 27 only. It contains three targets:

- `Open Screen Time` app
- `OpenScreenTimeReport` DeviceActivityReport extension
- `OpenScreenTimeMonitor` DeviceActivityMonitor extension

## build without signing

```sh
scripts/build-ios.sh
scripts/build-ios.sh --device
```

The simulator build is a compile check. FamilyControls and DeviceActivity do not work on the simulator, so run the app on a physical device.

## signing and entitlements

The app and both extensions carry these entitlements:

- `com.apple.developer.family-controls`
- `com.apple.security.application-groups` with `group.com.bevry.open-screentime`

The main app also carries:

- `com.apple.developer.family-controls.app-and-website-usage`

Steps for a device build with your Apple Developer team:

1. Request the Family Controls entitlement for the app, the report extension, and the monitor extension at [Family Controls distribution](https://developer.apple.com/contact/request/family-controls-distribution). Approval is required before distribution. Development provisioning profiles for the App IDs can work before final approval when the capability is enabled on the App IDs.
2. Register the App Group `group.com.bevry.open-screentime` and enable it for all three App IDs.
3. Set your team:

   ```sh
   DEVELOPMENT_TEAM=YOURTEAMID scripts/build-ios.sh --device
   ```

4. Or open `OpenScreenTime.xcodeproj` in Xcode, select the `OpenScreenTimeIOS` target, set the team, and run on the connected iPhone.

If your team cannot enable the Family Controls capabilities, the build fails at signing. Remove the two Family Controls keys from the entitlements files for a local UI-only build; the report and threshold features will not run.

## first run on iPhone

1. Open the app.
2. Tap **Allow Screen Time Access**. The system asks for Screen Time authorization.
3. The **Today** tab shows the Screen Time report from the report extension.
4. Open **Settings** and tap **Enable Threshold Monitoring** to enable Shortcuts threshold checks. Pick a granularity of 5, 10, 15, or 30 minutes. The default is 5 minutes.
5. Optional: enable the local HTTP API in Settings. The app shows its port. Other devices on the same network can reach `http://<iphone-ip>:<port>/v1/usage?date=today`.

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

### Data Access

When the authorization status is `.approvedWithDataAccess`, the app reads `DeviceActivityData.activityData(filteredBy:using:)` directly with hourly segments for the requested range. It writes a snapshot to the App Group for the App Intents and serves exact reports to the HTTP API with full device, application, and website filters.

Data Access rules from Apple:

- customer installs: EU devices with an EU Apple Account only
- development and testing: any region with an Apple-provided provisioning profile
- one app per device can hold the status; another app grants itself and your status resets

Verify these links before release:

- [activityData(filteredBy:using:)](https://developer.apple.com/documentation/deviceactivity/deviceactivitydata/activitydata(filteredby:using:))
- [AuthorizationStatus.approvedWithDataAccess](https://developer.apple.com/documentation/familycontrols/authorizationstatus/approvedwithdataaccess)
- [Family Controls App and Website Usage entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.family-controls.app-and-website-usage)
