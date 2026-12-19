import SwiftUI
import LibreScreenTimeCore

struct ContentView: View {
	@EnvironmentObject var model: AppModel
	@State private var renameTargetID: String?
	@State private var renameText = ""

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				header
				if model.needsPermissionSetup {
					permissionsCard
				} else if let error = model.errorMessage {
					errorCard(error)
				}
				if let report = model.report {
					summary(report)
					if !report.devices.isEmpty { devicesSection(report) }
					if !report.applications.isEmpty { applicationsSection(report) }
					if !report.websites.isEmpty { websitesSection(report) }
				}
				syncSection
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
		.alert("Rename Device", isPresented: Binding(get: { renameTargetID != nil }, set: { if !$0 { renameTargetID = nil } })) {
			TextField("Device name", text: $renameText)
			Button("Save") {
				let id = renameTargetID
				let name = renameText
				renameTargetID = nil
				if let id {
					Task { await model.renameDevice(id: id, to: name) }
				}
			}
			Button("Cancel", role: .cancel) { renameTargetID = nil }
		} message: {
			Text("Enter a new name for this device. Leave it empty to use the default name.")
		}
	}

	private var header: some View {
		HStack(alignment: .firstTextBaseline) {
			VStack(alignment: .leading, spacing: 4) {
				Text("Libre Screen Time")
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

	private var permissionsCard: some View {
		VStack(alignment: .leading, spacing: 12) {
			Label("Folder access needed", systemImage: "folder.badge.plus")
				.font(.headline)
			Text("Libre Screen Time reads Screen Time from two folders only. Grant these folders to Libre Screen Time.app in Files & Folders, not to a terminal. Do not grant Full Disk Access.")
				.fixedSize(horizontal: false, vertical: true)
			Text("Click a folder below to copy its path for the folder picker.")
				.font(.caption)
				.foregroundStyle(.secondary)
			VStack(alignment: .leading, spacing: 8) {
				ForEach(model.folders) { folder in
					PermissionFolderRow(folder: folder) { path in
						model.copyToPasteboard(path)
					}
				}
			}
			.padding(10)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

			Text("Steps")
				.font(.callout.weight(.semibold))
			VStack(alignment: .leading, spacing: 6) {
				Text("1. Click Open Files & Folders.")
				Text("2. Find Libre Screen Time.app in the Files & Folders list. If it is not listed or under + > Recently Requested, click + below the list, choose Choose App…, press Command-Shift-G, paste the app path with Copy App Path, press Return, and select Libre Screen Time.app. Quit and reopen System Settings if the list looks stale.")
				Text("3. Click the info button beside Libre Screen Time.app, then click + to open the folder picker.")
				Text("4. In the folder picker press Command-Shift-G, paste a folder path copied from above, press Return, and click Add. Repeat for the other folder.")
				Text("5. Click Done. The app detects the grants and fills the report automatically.")
			}
			.font(.callout)
			Text("macOS does not let apps prefill these folders or open the folder prompt directly, and denied folder probes do not create a Recently Requested entry. The manual Choose App and folder picker steps are expected.")
				.font(.caption)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)

			HStack {
				Button("Open Files & Folders") { model.openFilesAndFoldersSettings() }
					.buttonStyle(.borderedProminent)
				Button("Copy App Path") { model.copyToPasteboard(Bundle.main.bundlePath) }
				Button("Check Again") { Task { await model.refresh() } }
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
	}

	private func errorCard(_ message: String) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Label("Screen Time data is unavailable", systemImage: "exclamationmark.triangle")
				.font(.headline)
			Text(message)
				.textSelection(.enabled)
			HStack {
				Button("Open Files & Folders") { model.openFilesAndFoldersSettings() }
				Button("Check Again") { Task { await model.refresh() } }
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
				Text("Share via Shortcuts, HTTP API, or MCP.")
					.font(.caption)
					.foregroundStyle(.secondary)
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
				HStack(alignment: .center, spacing: 10) {
					Image(systemName: deviceSymbol(for: device))
						.font(.system(size: 16))
						.foregroundStyle(.secondary)
						.frame(width: 24, height: 24, alignment: .center)
						.accessibilityHidden(true)
					VStack(alignment: .leading, spacing: 2) {
						Text(device.deviceName)
							.lineLimit(1)
						Text(device.platform + (device.isEstimate ? " · estimate" : ""))
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					Spacer(minLength: 12)
					Text(TimeSupport.formatDuration(device.seconds))
						.monospacedDigit()
						.fontWeight(.medium)
					Button {
						renameText = device.deviceName
						renameTargetID = device.deviceID
					} label: {
						Image(systemName: "pencil")
					}
					.buttonStyle(.borderless)
					.foregroundStyle(.secondary)
					.help("Rename \(device.deviceName)")
					.accessibilityLabel("Rename \(device.deviceName)")
				}
				.padding(.vertical, 4)
				Divider()
			}
		}
	}

	private func deviceSymbol(for device: DeviceUsage) -> String {
		switch device.platform {
		case "macOS": return "desktopcomputer"
		case "iOS": return "iphone"
		case "iPadOS": return "ipad"
		case "tvOS": return "appletv"
		case "watchOS": return "applewatch"
		case "visionOS": return "visionpro"
		case "HomePod": return "homepod"
		default: return "questionmark.circle"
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

	private var syncSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("iPhone Sync")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				Toggle("Sync with iPhone over Bonjour (encrypted)", isOn: Binding(get: { model.syncEnabled }, set: { model.setSyncEnabled($0) }))
				HStack(spacing: 8) {
					Circle()
						.fill(model.syncRunning ? Color.green : Color.secondary)
						.frame(width: 8, height: 8)
					Text(model.syncRunning ? "Advertising as \(model.syncServiceName) on port \(model.syncPort)" : "iPhone sync is off")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				if let syncError = model.syncError {
					Text(syncError).foregroundStyle(.red).font(.caption)
				}
				Text("All sync traffic is end-to-end encrypted with X25519 key agreement and AES-GCM. The Mac serves only the encrypted sync endpoints, so pairing and sync are safe on public Wi-Fi. A pairing code is required for each iPhone.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				if model.syncRunning {
					if let code = model.pairingCode {
						HStack(alignment: .center, spacing: 16) {
							Text(code.code)
								.font(.system(size: 36, weight: .bold, design: .monospaced))
								.textSelection(.enabled)
							VStack(alignment: .leading, spacing: 4) {
								Text("Enter this code on the iPhone in Mac Sync within 10 minutes.")
									.font(.caption)
								Text("Expires \(code.expiresAt.formatted(date: .omitted, time: .standard)).")
									.font(.caption)
									.foregroundStyle(.secondary)
								Button("Cancel") { model.cancelPairingCode() }
							}
						}
						.padding(10)
						.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
						Button("New Pairing Code") { model.showPairingCode() }
					} else {
						Button("Show Pairing Code") { model.showPairingCode() }
					}
					if model.pairedPhones.isEmpty {
						Text("No paired iPhones yet.").font(.caption).foregroundStyle(.secondary)
					} else {
						Text("Paired iPhones").font(.callout.weight(.semibold))
						ForEach(model.pairedPhones) { phone in
							HStack {
								Image(systemName: "iphone").foregroundStyle(.secondary)
								Text(phone.name)
								Text("paired \(phone.pairedAt.formatted(date: .abbreviated, time: .shortened))")
									.font(.caption)
									.foregroundStyle(.secondary)
								Spacer()
								Button("Remove") { model.removePhone(phone) }
							}
						}
					}
				}
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
		}
	}

	private var automationSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Automation")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				Text("HTTP API and MCP")
					.font(.headline)
				Toggle("Serve HTTP API and MCP from the app", isOn: Binding(get: { model.serverEnabled }, set: { model.setServerEnabled($0) }))
				HStack {
					TextField("Port", text: $model.serverPort)
						.frame(width: 80)
						.textFieldStyle(.roundedBorder)
					TextField("Optional bearer token", text: $model.serverToken)
						.frame(maxWidth: 220)
						.textFieldStyle(.roundedBorder)
					Button("Apply") {
						if model.serverEnabled { model.startServer() }
					}
				}
				HStack(spacing: 8) {
					Circle()
						.fill(model.serverRunning ? Color.green : Color.secondary)
						.frame(width: 8, height: 8)
					Text(model.serverRunning ? "Serving at \(model.serverURL)" : "Server stopped")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				if let serverError = model.serverError {
					Text(serverError).foregroundStyle(.red).font(.caption)
				}
				Text("The server runs in the app process. It uses the folder grants of Libre Screen Time.app, so the CLI and MCP clients need no terminal file access.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				Text("curl '\(model.serverURL)/v1/usage?date=today&format=text'")
					.font(.system(.caption, design: .monospaced))
					.textSelection(.enabled)
				Button("Copy curl command") {
					model.copyToPasteboard("curl '\(model.serverURL)/v1/usage?date=today&format=text'")
				}
				Text("MCP server config (stdio, proxies to the app when it runs):")
					.font(.caption)
					.foregroundStyle(.secondary)
				Text(model.mcpConfig)
					.font(.system(.caption2, design: .monospaced))
					.textSelection(.enabled)
					.padding(8)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
				Text("HTTP MCP endpoint: \(model.serverURL)/mcp")
					.font(.system(.caption, design: .monospaced))
					.textSelection(.enabled)
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

			VStack(alignment: .leading, spacing: 8) {
				Text("Apple Shortcuts")
					.font(.headline)
				Text("Libre Screen Time provides App Intents for Shortcuts and Siri: Check Screen Time (Boolean), Get Screen Time (minutes), Get Screen Time Summary (text), and Refresh Screen Time Sync. Filter by device, applications, and websites.")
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

private struct PermissionFolderRow: View {
	let folder: PermissionFolder
	let onCopy: (String) -> Void
	@State private var copied = false

	var body: some View {
		Button {
			onCopy(folder.path)
			copied = true
			Task { @MainActor in
				try? await Task.sleep(for: .seconds(1.5))
				copied = false
			}
		} label: {
			HStack(alignment: .firstTextBaseline, spacing: 8) {
				Image(systemName: folder.readable ? "checkmark.circle.fill" : (folder.required ? "xmark.circle.fill" : "circle.dashed"))
					.foregroundStyle(folder.readable ? .green : (folder.required ? .orange : .secondary))
				VStack(alignment: .leading, spacing: 2) {
					Text(folder.title + (folder.required ? "" : " — optional"))
						.font(.callout.weight(.medium))
					Text(folder.path)
						.font(.system(.caption, design: .monospaced))
						.foregroundStyle(.secondary)
					Text(folder.purpose)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				Spacer(minLength: 8)
				VStack(alignment: .trailing, spacing: 4) {
					Image(systemName: copied ? "checkmark" : "doc.on.doc")
					Text(copied ? "Copied" : "Copy path")
				}
				.font(.caption)
				.foregroundStyle(copied ? .green : .secondary)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.help("Click to copy " + folder.path)
	}
}
