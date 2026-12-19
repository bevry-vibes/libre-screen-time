import SwiftUI
import OpenScreenTimeCore

struct MenuBarView: View {
	@EnvironmentObject var model: AppModel
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			if let report = model.report {
				Text("Today: \(TimeSupport.formatDuration(report.totalSeconds))")
					.font(.headline)
				ForEach(report.devices) { device in
					Text("\(device.deviceName): \(TimeSupport.formatDuration(device.seconds))")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				if !report.applications.isEmpty {
					Divider()
					ForEach(report.applications.prefix(3)) { item in
						Text("\(item.name) — \(TimeSupport.formatDuration(item.seconds))")
							.font(.caption)
					}
				}
			} else if let error = model.errorMessage {
				Text("Screen Time unavailable")
					.font(.headline)
				Text(error)
					.font(.caption)
					.foregroundStyle(.secondary)
					.frame(maxWidth: 280, alignment: .leading)
			} else {
				Text(model.isLoading ? "Loading Screen Time…" : "Screen Time")
			}

			Divider()
			Button("Open Dashboard") {
				openWindow(id: "main")
				NSApp.activate(ignoringOtherApps: true)
			}
			Button("Refresh") {
				Task { await model.refresh() }
			}
			.disabled(model.isLoading)
			if model.serverRunning {
				Button("Stop HTTP API") { model.stopServer() }
			} else {
				Button("Start HTTP API") { model.startServer() }
			}
			Divider()
			Button("Quit Open Screen Time") { NSApp.terminate(nil) }
		}
		.padding(8)
		.frame(minWidth: 240)
		.task { await model.refresh() }
	}
}
