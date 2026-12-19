import SwiftUI
import OpenScreenTimeCore

@main
struct OpenScreenTimeApp: App {
	init() {
		IOSUsageRuntime.shared.bootstrap()
	}

	var body: some Scene {
		WindowGroup {
			RootView()
		}
	}
}
