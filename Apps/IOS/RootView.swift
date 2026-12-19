import SwiftUI
import UIKit
@preconcurrency import FamilyControls
@preconcurrency import DeviceActivity
import LibreScreenTimeCore

struct RootView: View {
	var body: some View {
		TabView {
			TodayTab()
				.tabItem { Label("Today", systemImage: "hourglass") }
			MacSyncTab()
				.tabItem { Label("Mac Sync", systemImage: "laptopcomputer.and.iphone") }
			SettingsTab()
				.tabItem { Label("Settings", systemImage: "gearshape") }
		}
	}
}

struct TodayTab: View {
	@ObservedObject private var center = AuthorizationCenter.shared
	@State private var authError: String?
	@State private var statusMessage: String?
	@State private var refreshToken = 0
	@State private var ladderReached = ThresholdLadder.reachedMinutes()
	@State private var ladderRegistered = ThresholdLadder.isRegistered()
	private let hasEntitlement = IOSUsageRuntime.hasFamilyControlsEntitlement
	@StateObject private var sync = MacSyncController.shared

	private var todayInterval: DateInterval {
		let calendar = Calendar.current
		let start = calendar.startOfDay(for: Date())
		return DateInterval(start: start, end: max(Date(), start))
	}

	var body: some View {
		NavigationStack {
			ScrollView {
				VStack(alignment: .leading, spacing: 18) {
					authorizationCard

					if !(hasEntitlement && (center.authorizationStatus == .approved || center.authorizationStatus == .approvedWithDataAccess)), let combined = SyncedMacStore.shared.combinedSnapshot() {
						syncedMacCard(combined)
					}

					if hasEntitlement && (center.authorizationStatus == .approved || center.authorizationStatus == .approvedWithDataAccess) {
						VStack(alignment: .leading, spacing: 8) {
							Text("Screen Time Report")
								.font(.headline)
							Text("This report is calculated inside the Screen Time report extension and stays on this iPhone.")
								.font(.caption)
								.foregroundStyle(.secondary)
							DeviceActivityReport(.today, filter: DeviceActivityFilter(segment: .hourly(during: todayInterval)))
								.frame(height: 520)
								.id(refreshToken)
						}
						.padding(14)
						.frame(maxWidth: .infinity, alignment: .leading)
						.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
					}

					if hasEntitlement { thresholdCard }
					if let message = statusMessage {
						Text(message).font(.caption).foregroundStyle(.secondary)
					}
				}
				.padding()
			}
			.navigationTitle("Libre Screen Time")
			.onAppear { refreshLocalState() }
		}
	}

	private var authorizationCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Screen Time Access")
				.font(.headline)
			if !hasEntitlement {
				Label("Screen Time entitlement is not in this build", systemImage: "exclamationmark.triangle")
					.foregroundStyle(.orange)
				Text("This sideload build does not include the Family Controls entitlement. Apple does not grant Family Controls to free Personal Teams, so the iPhone app cannot read Screen Time data in this build. The macOS app provides full Screen Time data on this Mac.")
					.font(.subheadline)
				Text("For Screen Time on iPhone, sign with a paid Apple Developer Program team and build with scripts/build-ios.sh --family-controls.")
					.font(.caption)
					.foregroundStyle(.secondary)
			} else {
			switch center.authorizationStatus {
			case .notDetermined:
				Text("Allow Screen Time access to show your report and answer Shortcuts checks.")
					.font(.subheadline)
				Button("Allow Screen Time Access") {
					Task {
						do {
							try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
						} catch {
							authError = error.localizedDescription
						}
					}
				}
				.buttonStyle(.borderedProminent)
			case .denied:
				Text("Screen Time access is denied. Enable it in Settings > Screen Time, then return to this app.")
					.font(.subheadline)
			case .approved:
				Label("Screen Time access is allowed.", systemImage: "checkmark.seal.fill")
					.foregroundStyle(.green)
				Text("Exact per-application data is not available to the app process on this device. The report below is exact. Shortcuts checks use the threshold estimate.")
					.font(.caption)
					.foregroundStyle(.secondary)
			case .approvedWithDataAccess:
				Label("Data Access is active: exact values and filters are available.", systemImage: "checkmark.seal.fill")
					.foregroundStyle(.green)
			@unknown default:
				Text("Unknown authorization status.")
			}
			}
			if let authError {
				Text(authError).font(.caption).foregroundStyle(.red)
			}
		}
		.padding(14)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
	}

	private func syncedMacCard(_ combined: SyncedMacStore.Combined) -> some View {
		let now = Date()
		let start = Calendar.current.startOfDay(for: now)
		let report = UsageAnalytics.report(samples: combined.samples, devices: combined.devices, query: UsageQuery(start: start, end: max(now, start)), notes: combined.notes, generatedAt: combined.generatedAt)
		return VStack(alignment: .leading, spacing: 10) {
			HStack {
				Text("Synced from Mac")
					.font(.headline)
				Spacer()
				if sync.isSyncing { ProgressView() }
				Button("Refresh") { Task { _ = await sync.refreshAll() } }
					.font(.caption)
					.disabled(sync.isSyncing)
			}
			HStack(alignment: .firstTextBaseline, spacing: 8) {
				Text(formatDuration(report.totalSeconds))
					.font(.system(size: 32, weight: .bold, design: .rounded))
					.monospacedDigit()
				Text("today").font(.caption).foregroundStyle(.secondary)
			}
			ForEach(report.devices) { device in
				HStack {
					Image(systemName: device.platform == "macOS" ? "laptopcomputer" : "iphone").foregroundStyle(.secondary)
					Text(device.deviceName)
					Spacer()
					Text(formatDuration(device.seconds)).monospacedDigit()
				}
				.font(.subheadline)
			}
			if !report.applications.isEmpty {
				Divider()
				ForEach(report.applications.prefix(5)) { item in
					HStack {
						Text(item.name).lineLimit(1)
						Spacer()
						Text(formatDuration(item.seconds)).monospacedDigit()
					}
					.font(.caption)
				}
			}
			let latest = combined.generatedAt
			Text("Last synced \(latest.formatted(date: .abbreviated, time: .shortened)). Data stays encrypted in transit.")
				.font(.caption2)
				.foregroundStyle(.secondary)
		}
		.padding(14)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
	}

	private func formatDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		if hours > 0 { return "\(hours)h \(String(format: "%02d", minutes))m" }
		return "\(minutes)m"
	}

	private var thresholdCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Shortcuts Threshold Estimate")
				.font(.headline)
			Text("DeviceActivity threshold callbacks estimate all-application Screen Time for Shortcuts checks. Granularity is \(ThresholdLadder.stepMinutes()) minutes.")
				.font(.caption)
				.foregroundStyle(.secondary)
			HStack {
				Text("Reached today:")
				Spacer()
				Text(ladderReached.map { "\($0) min" } ?? "not recorded")
					.monospacedDigit()
					.bold()
			}
			HStack {
				Button(ladderRegistered ? "Refresh Threshold Monitoring" : "Enable Threshold Monitoring") {
					enableLadder()
				}
				.buttonStyle(.borderedProminent)
				Button("Refresh Report") {
					refreshToken += 1
					Task {
						await IOSUsageRuntime.shared.refreshSnapshot()
						statusMessage = "Snapshot refreshed at \(Date().formatted(date: .omitted, time: .shortened))."
						refreshLocalState()
					}
				}
				.buttonStyle(.bordered)
			}
		}
		.padding(14)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
	}

	private func enableLadder() {
		do {
			try ThresholdLadder.register(stepMinutes: ThresholdLadder.stepMinutes())
			statusMessage = "Threshold monitoring enabled with a \(ThresholdLadder.stepMinutes())-minute step."
		} catch {
			statusMessage = "Threshold monitoring failed: \(error.localizedDescription)"
		}
		refreshLocalState()
	}

	private func refreshLocalState() {
		ladderRegistered = ThresholdLadder.isRegistered()
		ladderReached = ThresholdLadder.reachedMinutes()
	}
}

@MainActor
final class SettingsModel: ObservableObject {
	@Published var serverRunning = false
	@Published var serverError: String?
	@Published var port: String = String(LibreScreenTimeVersion.defaultHTTPPort)
	@Published var token: String = ""
	@Published var message: String?
	@Published var stepMinutes: Int = ThresholdLadder.stepMinutes()
	private var server: HTTPServer?

	func startServer() {
		stopServer()
		serverError = nil
		guard let value = UInt16(port), value > 0 else {
			serverError = "Enter a port between 1 and 65535."
			return
		}
		let tokenValue = token.trimmingCharacters(in: .whitespacesAndNewlines)
		let router = HTTPRouter(provider: IOSUsageRuntime.shared, token: tokenValue.isEmpty ? nil : tokenValue)
		let server = HTTPServer(router: router, host: "0.0.0.0", port: value)
		do {
			try server.start()
			self.server = server
			serverRunning = true
		} catch {
			serverError = error.localizedDescription
		}
	}

	func stopServer() {
		server?.stop()
		server = nil
		serverRunning = false
	}

	func enableLadder() {
		do {
			try ThresholdLadder.register(stepMinutes: stepMinutes)
			message = "Threshold monitoring enabled with a \(stepMinutes)-minute step."
		} catch {
			message = "Threshold monitoring failed: \(error.localizedDescription)"
		}
	}

	func disableLadder() {
		ThresholdLadder.stop()
		message = "Threshold monitoring disabled."
	}
}

struct SettingsTab: View {
	@ObservedObject private var center = AuthorizationCenter.shared
	@StateObject private var model = SettingsModel()
	@State private var statuses: [SourceStatus] = []

	var body: some View {
		NavigationStack {
			Form {
				Section("Screen Time") {
					HStack {
						Text("Family Controls entitlement")
						Spacer()
						Text(IOSUsageRuntime.hasFamilyControlsEntitlement ? "Present" : "Missing")
							.foregroundStyle(.secondary)
					}
					if !IOSUsageRuntime.hasFamilyControlsEntitlement {
						Text("Free Personal Teams cannot sign the Family Controls entitlement. This sideload build runs the app shell and options only. Use the macOS app for Screen Time data, or a paid team with scripts/build-ios.sh --family-controls for iPhone data.")
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					HStack {
						Text("Authorization")
						Spacer()
						Text(IOSUsageRuntime.describe(center.authorizationStatus))
							.foregroundStyle(.secondary)
					}
					if IOSUsageRuntime.hasFamilyControlsEntitlement && center.authorizationStatus == .notDetermined {
						Button("Allow Screen Time Access") {
							Task { try? await AuthorizationCenter.shared.requestAuthorization(for: .individual) }
						}
					}
					Text("Data Access (exact values and filters) needs the Family Controls App and Website Usage capability and approval. Apple lets customer installs use it only in the EU. Development profiles can use it in other regions.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}

				if IOSUsageRuntime.hasFamilyControlsEntitlement {
				Section("Shortcuts Threshold Estimate") {
					Picker("Granularity", selection: $model.stepMinutes) {
						Text("5 minutes").tag(5)
						Text("10 minutes").tag(10)
						Text("15 minutes").tag(15)
						Text("30 minutes").tag(30)
					}
					Button("Enable Threshold Monitoring") { model.enableLadder() }
					Button("Disable Threshold Monitoring", role: .destructive) { model.disableLadder() }
					if let message = model.message {
						Text(message).font(.caption).foregroundStyle(.secondary)
					}
				}
				}

				Section("Local HTTP API") {
					Toggle("Run HTTP API while the app is open", isOn: Binding(get: { model.serverRunning }, set: { newValue in
						if newValue { model.startServer() } else { model.stopServer() }
					}))
					TextField("Port", text: $model.port)
						.keyboardType(.numberPad)
					TextField("Optional bearer token", text: $model.token)
					if let serverError = model.serverError {
						Text(serverError).font(.caption).foregroundStyle(.red)
					}
					Text("The API listens on all local interfaces at http://<iphone-ip>:\(model.port). Keep it on trusted networks only.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}

				Section("Sources") {
					ForEach(statuses) { source in
						VStack(alignment: .leading, spacing: 2) {
							Text(source.id).font(.footnote.monospaced())
							Text(source.note).font(.caption).foregroundStyle(.secondary)
						}
					}
				}
			}
			.navigationTitle("Settings")
			.task {
				statuses = await IOSUsageRuntime.shared.status()
			}
		}
	}
}

struct MacSyncTab: View {
	@StateObject private var controller = MacSyncController.shared
	@State private var pairingTarget: DiscoveredMac?
	@State private var pairingCode = ""
	@State private var manualAddress = ""
	@State private var manualCode = ""

	var body: some View {
		NavigationStack {
			Form {
				Section("Paired Macs") {
					if controller.pairedMacs.isEmpty {
						Text("No paired Macs yet. Turn on iPhone Sync in the Libre Screen Time Mac app, click Show Pairing Code, then find and pair the Mac here.")
							.font(.caption)
							.foregroundStyle(.secondary)
					}
					ForEach(controller.pairedMacs) { mac in
						HStack(alignment: .center) {
							VStack(alignment: .leading, spacing: 2) {
								Text(mac.name)
								Text(mac.lastSyncedAt.map { "Last synced \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not synced yet")
									.font(.caption)
									.foregroundStyle(.secondary)
								if let address = mac.manualAddress {
									Text(address).font(.caption2.monospaced()).foregroundStyle(.secondary)
								}
							}
							Spacer()
							Button("Remove", role: .destructive) { controller.remove(mac) }
								.font(.caption)
						}
					}
					Button {
						Task { _ = await controller.refreshAll() }
					} label: {
						HStack(spacing: 8) {
							if controller.isSyncing { ProgressView() }
							Text("Refresh Sync")
						}
					}
					.disabled(controller.pairedMacs.isEmpty || controller.isSyncing)
				}

				Section("Find a Mac on This Network") {
					Button {
						Task { await controller.discover() }
					} label: {
						HStack(spacing: 8) {
							if controller.isDiscovering { ProgressView() }
							Text("Find Macs")
						}
					}
					.disabled(controller.isDiscovering)
					ForEach(controller.discovered, id: \.id) { mac in
						HStack {
							VStack(alignment: .leading, spacing: 2) {
								Text(mac.name)
								Text(mac.info.pairingAvailable ? "Ready to pair" : "Tap Pair, then enter the 6-digit code shown on the Mac")
									.font(.caption)
									.foregroundStyle(.secondary)
							}
							Spacer()
							Button("Pair") {
								pairingCode = ""
								pairingTarget = mac
								Task { await controller.requestPairing(for: mac) }
							}
							.disabled(controller.isSyncing)
						}
					}
				}

				Section("Pair Manually") {
					TextField("Mac address (host:port)", text: $manualAddress)
						.textInputAutocapitalization(.never)
						.autocorrectionDisabled()
					TextField("6-digit pairing code", text: $manualCode)
						.keyboardType(.numberPad)
					Button("Pair Manually") {
						let address = manualAddress
						let code = manualCode
						Task {
							await controller.pairManual(address: address, code: code)
							manualCode = ""
						}
					}
					.disabled(manualAddress.isEmpty || manualCode.isEmpty || controller.isSyncing)
					Text("Use this when Bonjour is blocked on the network. Enter the Mac IP address and port \(LibreScreenTimeVersion.defaultSyncPort), for example 192.168.1.20:\(LibreScreenTimeVersion.defaultSyncPort).")
						.font(.caption2)
						.foregroundStyle(.secondary)
				}

				Section("Encryption") {
					Text("All sync traffic is end-to-end encrypted with X25519 key agreement and AES-GCM. The Mac serves only encrypted sync endpoints, so pairing and sync are safe on public Wi-Fi. Bonjour reveals the Mac service name on the local network.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}

				if let message = controller.statusMessage {
					Section {
						Text(message)
							.font(.caption)
							.foregroundStyle(.secondary)
					}
				}
			}
			.navigationTitle("Mac Sync")
			.alert("Enter Pairing Code", isPresented: Binding(get: { pairingTarget != nil }, set: { if !$0 { pairingTarget = nil } })) {
				TextField("6-digit code", text: $pairingCode)
					.keyboardType(.numberPad)
				Button("Pair") {
					let target = pairingTarget
					let code = pairingCode
					pairingTarget = nil
					if let target {
						Task { await controller.pair(discovered: target, code: code) }
					}
				}
				Button("Cancel", role: .cancel) { pairingTarget = nil }
			} message: {
				Text("Enter the 6-digit code shown in the pairing window on the Mac. If no window appears, click Show Pairing Code in the Mac app.")
			}
			.onAppear { controller.reload() }
		}
	}
}
