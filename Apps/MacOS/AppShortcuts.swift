import AppIntents
import LibreScreenTimeCore

struct LibreScreenTimeAppShortcuts: AppShortcutsProvider {
	static var appShortcuts: [AppShortcut] {
		AppShortcut(
			intent: CheckScreenTimeIntent(),
			phrases: [
				"Check my screen time in \(.applicationName)",
				"Is my screen time over the limit in \(.applicationName)",
			],
			shortTitle: "Check Screen Time",
			systemImageName: "hourglass"
		)
		AppShortcut(
			intent: GetScreenTimeIntent(),
			phrases: [
				"Get my screen time in \(.applicationName)",
				"How much screen time today in \(.applicationName)",
			],
			shortTitle: "Get Screen Time",
			systemImageName: "hourglass.badge.plus"
		)
		AppShortcut(
			intent: GetScreenTimeSummaryIntent(),
			phrases: [
				"Get my screen time summary in \(.applicationName)",
			],
			shortTitle: "Get Screen Time Summary",
			systemImageName: "doc.text.magnifyingglass"
		)
		AppShortcut(
			intent: RefreshScreenTimeSyncIntent(),
			phrases: [
				"Refresh my screen time sync in \(.applicationName)",
				"Sync my screen time in \(.applicationName)",
			],
			shortTitle: "Refresh Screen Time Sync",
			systemImageName: "arrow.triangle.2.circlepath"
		)
	}
}
