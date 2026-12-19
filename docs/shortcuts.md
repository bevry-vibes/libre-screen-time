# Apple Shortcuts intents

Libre Screen Time provides App Intents on macOS and iOS. Shortcuts, Siri, and the Shortcuts app discover them automatically after the app is installed.

## intents

### Check Screen Time

Check whether Screen Time today is strictly more than a time limit.

Parameters:

| parameter | type | default | meaning |
| --- | --- | --- | --- |
| Time Limit | duration | 2 hours | The limit. The check is true only when total Screen Time is greater than the limit. |
| Device | device entity | empty | Limit to one device. Empty includes all included devices. |
| Applications | application entities | empty | Limit to selected applications. Empty includes all applications. |
| Websites | website entities | empty | Limit to selected websites. Empty applies no website filter. |
| Include Synced Devices | boolean | true | Include synced devices on the same Apple Account. |

Result: a boolean. The dialog also states the total and the limit.

### Get Screen Time

Get total Screen Time today in whole minutes. It accepts Device, Applications, Websites, and Include Synced Devices. Result: an integer number of minutes.

### Get Screen Time Summary

Get a readable text summary of today with the same filters. Result: text.

## Siri phrases

The app declares these App Shortcut phrases:

- "Check my screen time in Libre Screen Time"
- "Is my screen time over the limit in Libre Screen Time"
- "Get my screen time in Libre Screen Time"
- "How much screen time today in Libre Screen Time"
- "Get my screen time summary in Libre Screen Time"

## example Shortcut

1. Add **Check Screen Time**.
2. Set **Time Limit** to 2 hours.
3. Leave **Device**, **Applications**, and **Websites** empty to check all activity.
4. Add **If** and test whether **Check Screen Time** is true.
5. In the true branch, add **Set Focus** or **Show Notification**.

Filtered examples:

- Check whether Safari passed 90 minutes: set **Applications** to Safari and **Time Limit** to 90 minutes.
- Check whether GitHub passed 30 minutes: set **Websites** to `github.com` and **Time Limit** to 30 minutes.
- Check only the iPhone: set **Device** to the iPhone device entity.

## entities

- **Device**: this Mac, this iPhone, and synced device entities.
- **Application**: installed applications and applications found in recent usage. The entity id is the bundle identifier.
- **Website**: domains from recent website usage. The entity id is the domain.

Entity suggestions come from the active provider. On macOS they include installed applications and recent website domains. On iOS with Data Access they include installed applications and visited web domains from FamilyActivityData.

## behavior by platform

| platform | Check Screen Time | Filters | Certainty |
| --- | --- | --- | --- |
| macOS | Reads local Biome and knowledgeC data, including synced devices. | Device, application, and website filters work. | Exact. |
| iOS with Data Access | Reads DeviceActivity data directly. | Device, application, and website filters work. | Exact. |
| iOS without Data Access | Uses the DeviceActivity threshold ladder. | All applications only. Filtered checks return an error. | Estimate with the configured step. |

## macOS requirements

The macOS app needs folder-scoped Full Disk Access for two folders: `~/Library/Biome/streams/restricted` and `~/Library/Application Support/Knowledge`. If a grant is missing, the intent returns an error that names the missing folders. The app runs in the background when Shortcuts invokes an intent.

## iOS requirements

The iOS app needs the Family Controls entitlement and Screen Time authorization. A free Personal Team sideload build has no Family Controls entitlement, so intents return an explanation. A paid team build with `scripts/build-ios.sh --family-controls` enables Screen Time. Without Data Access, enable threshold monitoring in the app's Settings tab first. With Data Access, the app must hold `.approvedWithDataAccess`, which Apple limits to EU accounts and devices for customer installs. See [ios.md](ios.md).

## privacy

All intent data is read and evaluated on the device. Nothing is uploaded.
