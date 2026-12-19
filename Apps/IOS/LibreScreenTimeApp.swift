import SwiftUI
import LibreScreenTimeCore

@main
struct LibreScreenTimeApp: App {
	init() {
		IOSUsageRuntime.shared.bootstrap()
	}

	var body: some Scene {
		WindowGroup {
			RootView()
		}
	}
}
