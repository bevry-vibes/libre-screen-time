import SwiftUI
import OpenScreenTimeCore

struct ContentView: View {
	@EnvironmentObject var model: AppModel

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				header
				if let error = model.errorMessage {
					errorCard(error)
				}
				if let report = model.report {
					summary(report)
					if !report.devices.isEmpty { devicesSection(report) }
					if !report.applications.isEmpty { applicationsSection(report) }
					if !report.websites.isEmpty { websitesSection(report) }
				}
				automationSection
				sourcesSection
			}
			.padding(24)
		}
		.toolbar {
			ToolbarItemGroup {
				Button {
					Task { await model.refresh() }
				} label: {
					Label("Refresh", systemImage: "arrow.clockwise")
				}
				.disabled(model.isLoading)
			}
		}
	}

	private var header: some View {
		HStack(alignment: .firstTextBaseline) {
			VStack(alignment: .leading, spacing: 4) {
				Text("Open Screen Time")
					.font(.largeTitle.bold())
				Text("Screen Time observations from this Mac and synced devices.")
					.foregroundStyle(.secondary)
			}
			Spacer()
			if let updated = model.lastUpdated {
				Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}

	private func errorCard(_ message: String) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Label("Screen Time data is not readable", systemImage: "lock.trianglebadge.exclamationmark")
				.font(.headline)
			Text(message)
				.textSelection(.enabled)
			if model.needsFullDiskAccess {
				Text("Grant Full Disk Access to Open Screen Time.app in System Settings > Privacy & Security > Full Disk Access. Do not grant Full Disk Access to a terminal. Then click Check Again.")
					.foregroundStyle(.secondary)
				HStack {
					Button("Open Full Disk Access Settings") { model.openFullDiskAccessSettings() }
					Button("Check Again") { Task { await model.refresh() } }
				}
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
	}

	private func summary(_ report: UsageReport) -> some View {
		HStack(alignment: .center, spacing: 24) {
			VStack(alignment: .leading, spacing: 6) {
				Text("Today")
					.font(.headline)
					.foregroundStyle(.secondary)
				HStack(alignment: .firstTextBaseline, spacing: 8) {
					Text(TimeSupport.formatDuration(report.totalSeconds))
						.font(.system(size: 44, weight: .bold, design: .rounded))
						.monospacedDigit()
					if report.totalIsEstimate {
						Text("estimate")
							.font(.caption.bold())
							.padding(.horizontal, 8)
							.padding(.vertical, 2)
							.background(.orange.opacity(0.2), in: Capsule())
					}
				}
				Text("All applications — since \(report.rangeStart.formatted(date: .omitted, time: .shortened))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Spacer()
			VStack(alignment: .trailing, spacing: 4) {
				Text("Sessions")
					.font(.caption)
					.foregroundStyle(.secondary)
				Text("Share via Shortcuts, HTTP API, or MCP.")
					.font(.caption)
			}
		}
		.padding(20)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
	}

	private func devicesSection(_ report: UsageReport) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Devices")
				.font(.title3.bold())
			ForEach(report.devices) { device in
				HStack {
					Image(systemName: device.deviceID == DeviceInfo.localID ? "laptopcomputer" : "iphone")
						.foregroundStyle(.secondary)
					VStack(alignment: .leading, spacing: 2) {
						Text(device.deviceName)
						Text(device.platform + (device.isEstimate ? " · estimate" : ""))
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					Spacer()
					Text(TimeSupport.formatDuration(device.seconds))
						.monospacedDigit()
						.fontWeight(.medium)
				}
				.padding(.vertical, 4)
				Divider()
			}
		}
	}

	private func applicationsSection(_ report: UsageReport) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Applications")
				.font(.title3.bold())
			ForEach(report.applications.prefix(12)) { item in
				UsageBarRow(name: item.name, detail: item.identifier, seconds: item.seconds, maximum: report.applications.first?.seconds ?? 1)
			}
		}
	}

	private func websitesSection(_ report: UsageReport) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Websites")
				.font(.title3.bold())
			ForEach(report.websites.prefix(12)) { item in
				UsageBarRow(name: item.identifier, detail: nil, seconds: item.seconds, maximum: report.websites.first?.seconds ?? 1)
			}
		}
	}

	private var automationSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Automation")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				Text("HTTP API")
					.font(.headline)
				HStack {
					if model.serverRunning {
						Button("Stop HTTP API") { model.stopServer() }
					} else {
						Button("Start HTTP API") { model.startServer() }
					}
					TextField("Port", text: $model.serverPort)
						.frame(width: 80)
						.textFieldStyle(.roundedBorder)
					TextField("Optional bearer token", text: $model.serverToken)
						.frame(maxWidth: 220)
						.textFieldStyle(.roundedBorder)
				}
				if let serverError = model.serverError {
					Text(serverError).foregroundStyle(.red).font(.caption)
				}
				Text("curl '\(model.serverURL)/v1/usage?date=today&format=text'")
					.font(.system(.caption, design: .monospaced))
					.textSelection(.enabled)
				Button("Copy curl command") {
					model.copyToPasteboard("curl '\(model.serverURL)/v1/usage?date=today&format=text'")
				}
				Text("MCP server config (stdio):")
					.font(.caption)
					.foregroundStyle(.secondary)
				Text(model.mcpConfig)
					.font(.system(.caption2, design: .monospaced))
					.textSelection(.enabled)
					.padding(8)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

			VStack(alignment: .leading, spacing: 8) {
				Text("Apple Shortcuts")
					.font(.headline)
				Text("Open Screen Time provides App Intents for Shortcuts and Siri: Check Screen Time (Boolean), Get Screen Time (minutes), and Get Screen Time Summary (text). Filter by device, applications, and websites.")
				Button("Open Shortcuts") { model.openShortcuts() }
				Text("Example: if Check Screen Time (Time Limit 2 hours) is true, turn on a Focus mode.")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
		}
	}

	private var sourcesSection: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text("Sources")
				.font(.title3.bold())
			ForEach(model.sources) { source in
				HStack(alignment: .firstTextBaseline) {
					Image(systemName: source.readable ? "checkmark.circle.fill" : "xmark.circle.fill")
						.foregroundStyle(source.readable ? .green : .orange)
					VStack(alignment: .leading, spacing: 2) {
						Text(source.id).font(.callout)
						Text(source.path).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
						if !source.note.isEmpty { Text(source.note).font(.caption).foregroundStyle(.secondary) }
					}
					Spacer()
					if let count = source.recordCount {
						Text("\(count) records").font(.caption).foregroundStyle(.secondary)
					}
				}
			}
		}
	}
}

struct UsageBarRow: View {
	let name: String
	let detail: String?
	let seconds: Double
	let maximum: Double

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(alignment: .firstTextBaseline) {
				Text(name).lineLimit(1)
				if let detail, detail != name {
					Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
				}
				Spacer()
				Text(TimeSupport.formatDuration(seconds)).monospacedDigit().fontWeight(.medium)
			}
			GeometryReader { geometry in
				ZStack(alignment: .leading) {
					RoundedRectangle(cornerRadius: 3).fill(.quaternary)
					RoundedRectangle(cornerRadius: 3).fill(Color.accentColor).frame(width: max(4, geometry.size.width * CGFloat(maximum > 0 ? seconds / maximum : 0)))
				}
			}
			.frame(height: 6)
		}
	}
}
