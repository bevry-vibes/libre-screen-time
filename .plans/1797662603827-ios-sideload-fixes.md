* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797662603827-ios-sideload-fixes.companion.md](1797662603827-ios-sideload-fixes.companion.md)

# iOS free-team sideload fixes

## Goal

Make `scripts/build-ios.sh --device --install` work with the connected iPhone and a free Personal Team.

## Findings

- With Developer Mode enabled, `xcodebuild` on `generic/platform=iOS` still said the team had no devices. A concrete device destination with `-allowProvisioningDeviceRegistration` registered the iPhone and created profiles.
- The Personal Team provisioning profile rejected `com.apple.security.application-groups`, so Debug sideload entitlements are now empty. App Groups remain in the Release configuration for paid teams.
- The iOS installer rejected the report extension because its Info.plist had no `NSExtension` dictionary. Added `NSExtension` with `NSExtensionPointIdentifier = com.apple.deviceactivityui.report-extension` and `NSExtensionAttributes.DeviceActivityReportExtension.ContextIdentifiers = [LibreScreenTimeToday]`. Kept `EXAppExtensionAttributes`. No `NSExtensionPrincipalClass`.
- The build and install succeeded. The first launch failed because the Apple Development certificate is not trusted on the iPhone yet. Trust it in Settings > General > VPN & Device Management.

## Changes

- Bump version to 0.2.1.
- `scripts/build-ios.sh` uses the paired device destination, registers the device, and prints the trust step when launch fails.
- Docs and DESIGN record the findings and the trust step.

## Verification

- `swift test`: 23 tests pass.
- macOS app builds and signs; simulator, signed device, and unsigned device builds pass.
- App installed on the connected iPhone (com.bevry.libre-screen-time).
- Launch pending owner trust of the Apple Development certificate on the iPhone.
