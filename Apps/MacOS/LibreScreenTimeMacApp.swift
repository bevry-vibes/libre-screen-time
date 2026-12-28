import SwiftUI
import LibreScreenTimeCore

@main
struct LibreScreenTimeMacApp: App {
	@StateObject private var model: AppModel

	init() {
		LoginAgent.handleCommandLineIfRequested()
		LibreScreenTimeRuntime.shared.register(MacUsageService())
		let model = AppModel()
		_model = StateObject(wrappedValue: model)
		Task { @MainActor in
			await model.bootstrap()
		}
	}

	var body: some Scene {
		Window("Libre Screen Time", id: "main") {
			ContentView()
				.environmentObject(model)
				.frame(minWidth: 780, minHeight: 680)
				.task { await model.refresh() }
		}
		.windowResizability(.contentMinSize)
		.defaultLaunchBehavior(.suppressed)

		MenuBarExtra {
			MenuBarView()
				.environmentObject(model)
		} label: {
			Label(model.menuBarTitle, systemImage: "hourglass")
		}
		.menuBarExtraStyle(.menu)
	}
}
