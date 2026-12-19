import SwiftUI
import OpenScreenTimeCore

@main
struct OpenScreenTimeMacApp: App {
	@StateObject private var model = AppModel()

	init() {
		OpenScreenTimeRuntime.shared.register(MacUsageService())
	}

	var body: some Scene {
		Window("Open Screen Time", id: "main") {
			ContentView()
				.environmentObject(model)
				.frame(minWidth: 760, minHeight: 640)
				.task { await model.refresh() }
		}
		.windowResizability(.contentMinSize)

		MenuBarExtra {
			MenuBarView()
				.environmentObject(model)
		} label: {
			Label(model.menuBarTitle, systemImage: "hourglass")
		}
		.menuBarExtraStyle(.menu)
	}
}
