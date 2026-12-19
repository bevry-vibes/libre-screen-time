# Apple Shortcuts intents

Libre Screen Time provides App Intents on macOS and iOS. Shortcuts, Siri, and the Shortcuts app discover them automatically after the app is installed.

## intents

### Get Devices

Get the device entities available for filtering Check Screen Time, Get Screen Time, and Get Screen Time Summary. Takes no parameters. Result: a list of device entities. Use a Shortcuts **Filter** or **Choose from List** action and pass the selection into the **Devices** input.

### Get Applications

Get the application entities available for filtering. Takes no parameters. Result: a list of application entities, sorted by name, combining installed Mac apps and apps from recent usage across the Mac and synced devices. Use a Shortcuts **Filter** or **Choose from List** action and pass the selection into the **Applications** input.

### Get Websites

Get the website entities available for filtering. Takes no parameters. Result: a list of website entities, sorted by domain. Use a Shortcuts **Filter** or **Choose from List** action and pass the selection into the **Websites** input.

### Check Screen Time

Check whether Screen Time today is strictly more than a time limit.

Parameters:

| parameter | type | default | meaning |
| --- | --- | --- | --- |
| Time Limit | duration | 2 hours | The limit. The check is true only when total Screen Time is greater than the limit. |
| Devices | device entities | empty | Limit to selected devices. Empty includes all included devices. |
| Applications | application entities | empty | Limit to selected applications. Empty includes all applications. |
| Websites | website entities | empty | Limit to selected websites. Empty applies no website filter. |
| Include Synced Devices | boolean | true | Include synced devices on the same Apple Account. |

Result: a boolean. The dialog also states the total and the limit.

### Get Screen Time

Get total Screen Time today in whole minutes. It accepts Devices, Applications, Websites, and Include Synced Devices. Result: an integer number of minutes.

### Get Screen Time Summary

Get a readable text summary of today with the same filters. Result: text.

### Refresh Screen Time Sync

Pull the latest encrypted Screen Time snapshot from paired Macs on iPhone, or refresh the local snapshot on Mac. It takes no parameters. Result: a text summary of what was synced.

## Siri phrases

The app declares these App Shortcut phrases:

- "Check my screen time in Libre Screen Time"
- "Is my screen time over the limit in Libre Screen Time"
- "Get my screen time in Libre Screen Time"
- "How much screen time today in Libre Screen Time"
- "Get my screen time summary in Libre Screen Time"
- "Refresh my screen time sync in Libre Screen Time"
- "Sync my screen time in Libre Screen Time"

## example Shortcut

1. Add **Check Screen Time**.
2. Set **Time Limit** to 2 hours.
3. Leave **Devices**, **Applications**, and **Websites** empty to check all activity.
4. Add **If** and test whether **Check Screen Time** is true.
5. In the true branch, add **Set Focus** or **Show Notification**.

Dynamic filter example:

1. Add **Get Applications**.
2. Add **Filter** to keep names containing `Safari`.
3. Add **Check Screen Time**, set **Time Limit** to 90 minutes, and set **Applications** to the filtered result.
4. Add **If** and test whether the check is true.

Filtered examples:

- Check whether Safari passed 90 minutes: set **Applications** to Safari and **Time Limit** to 90 minutes. Safari time from Mac and iPhone is merged into one application entry across devices.
- Check whether GitHub passed 30 minutes: set **Websites** to `github.com` and **Time Limit** to 30 minutes.
- Check only the iPhone: add **Get Devices**, filter or choose the iPhone, and pass it into **Devices**.

## entities

- **Device**: this Mac, this iPhone, and synced device entities. Aliases set in the dashboard are used as display names.
- **Application**: installed applications and applications found in recent usage across the Mac and synced devices. Cross-platform Apple apps share a canonical entity id, such as `com.apple.Safari` for Mac and iPhone Safari.
- **Website**: domains from recent website usage. The entity id is the domain.

Entity suggestions come from the active provider. On macOS they include installed applications, recent application usage across synced devices, and recent website domains. On iOS with Data Access they include installed applications and visited web domains from FamilyActivityData.

## behavior by platform

| platform | Check Screen Time | Filters | Certainty |
| --- | --- | --- | --- |
| macOS | Reads local Biome and knowledgeC data, including synced devices. | Device, application, and website filters work. | Exact. |
| iOS with Data Access | Reads DeviceActivity data directly. | Device, application, and website filters work. | Exact. |
| iOS with a paired Mac and no own data | Uses the synced encrypted Mac snapshot. | Device, application, and website filters work on synced data. | Exact for the snapshot time; “as of” the last sync. |
| iOS without Data Access or paired Mac | Uses the DeviceActivity threshold ladder. | All applications only. Filtered checks return an error. | Estimate with the configured step. |

## macOS requirements

The macOS app needs folder grants in Files & Folders for `~/Library/Biome` and `~/Library/Application Support/Knowledge`. If a grant is missing, the intent returns an error that names the missing folders. The app runs in the background when Shortcuts invokes an intent.

## iOS requirements

The iOS app needs the Family Controls entitlement and Screen Time authorization for iPhone's own Screen Time. A free Personal Team sideload build has no Family Controls entitlement, so it uses synced Mac snapshots when a Mac is paired. Pair in the Mac Sync tab first. A paid team build with `scripts/build-ios.sh --family-controls` enables iPhone Screen Time. Without Data Access, enable threshold monitoring in Settings first. With Data Access, the app must hold `.approvedWithDataAccess`, which Apple limits to EU accounts and devices for customer installs. See [ios.md](ios.md).

## privacy

All intent data is read and evaluated on the device. Nothing is uploaded. Mac snapshots arrive over the local network with X25519 and AES-GCM encryption.
