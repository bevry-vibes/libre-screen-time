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
