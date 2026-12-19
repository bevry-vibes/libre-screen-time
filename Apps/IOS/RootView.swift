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
	@State private var period: UsagePeriod = .day
	@State private var weekStart: Date = UsageWeekCalendar.weekStart(for: Date())
	@State private var didAutoRefresh = false
	@State private var ladderReached = ThresholdLadder.reachedMinutes()
	@State private var ladderRegistered = ThresholdLadder.isRegistered()
	private let hasEntitlement = IOSUsageRuntime.hasFamilyControlsEntitlement
	@StateObject private var sync = MacSyncController.shared

	private var todayInterval: DateInterval {
		let calendar = Calendar.current
		let start = calendar.startOfDay(for: Date())
		return DateInterval(start: start, end: max(Date(), start))
	}

	private var isLocalAuthorized: Bool {
		hasEntitlement && (center.authorizationStatus == .approved || center.authorizationStatus == .approvedWithDataAccess)
	}

	var body: some View {
		NavigationStack {
			IOSPage {
				VStack(alignment: .leading, spacing: IOSDesign.sectionSpacing) {
					IOSPageHeader(title: "Libre Screen Time", subtitle: "Screen Time observations from your synced Mac and this iPhone.")
					periodControls
					if isLocalAuthorized {
						reportCard
						if period == .day { thresholdCard }
						authorizationCard
					} else {
						syncedSection
						authorizationCard
					}
				}
			}
			.refreshable {
				_ = await sync.refreshAll()
			}
			.toolbar(.hidden, for: .navigationBar)
			.onAppear { refreshLocalState() }
			.onChange(of: sync.retentionSetting) { _, _ in
				clampWeekStart()
			}
			.task {
				guard !didAutoRefresh else { return }
				didAutoRefresh = true
				if !sync.pairedMacs.isEmpty {
					_ = await sync.refreshAll(notifyStatus: false)
				}
			}
		}
	}

	private var currentWeekStart: Date {
		UsageWeekCalendar.weekStart(for: Date())
	}

	private var periodControls: some View {
		VStack(spacing: 12) {
			Picker("Period", selection: $period) {
				ForEach(UsagePeriod.allCases) { option in
					Text(option.title).tag(option)
				}
			}
			.pickerStyle(.segmented)
			if period == .week {
				weekNavigator
			}
		}
	}

	private var weekNavigator: some View {
		let combined = isLocalAuthorized ? nil : SyncedMacStore.shared.combinedSnapshot(policy: sync.retentionSetting.policy)
		let earliest = earliestWeekStart(for: combined)
		let current = currentWeekStart
		let effectiveStart = min(max(weekStart, earliest), current)
		return HStack(spacing: 12) {
			Button {
				stepWeek(-1, earliest: earliest)
			} label: {
				Image(systemName: "chevron.left")
					.font(.footnote.weight(.semibold))
					.frame(width: 34, height: 34)
			}
			.buttonStyle(.bordered)
			.disabled(effectiveStart <= earliest)
			.accessibilityLabel("Previous week")

			Spacer(minLength: 8)
			VStack(spacing: 2) {
				Text(UsageWeekCalendar.rangeLabel(startingAt: effectiveStart))
					.font(.subheadline.weight(.semibold))
					.monospacedDigit()
				if effectiveStart == current {
					Text("This week").font(.caption2).foregroundStyle(.secondary)
				} else {
					Text("Retention: \(sync.retentionSetting.policy.title)").font(.caption2).foregroundStyle(.secondary)
				}
			}
			Spacer(minLength: 8)

			Button {
				stepWeek(1, earliest: earliest)
			} label: {
				Image(systemName: "chevron.right")
					.font(.footnote.weight(.semibold))
					.frame(width: 34, height: 34)
			}
			.buttonStyle(.bordered)
			.disabled(effectiveStart >= current)
			.accessibilityLabel("Next week")
		}
	}

	private func earliestWeekStart(for combined: SyncedMacStore.Combined?) -> Date {
		let now = Date()
		let calendar = Calendar.current
		let policy = sync.retentionSetting.policy
		if isLocalAuthorized {
			if let cutoff = policy.cutoff(now: now, calendar: calendar) {
				return UsageWeekCalendar.weekStart(for: cutoff)
			}
			let fallback = calendar.date(byAdding: .day, value: -26 * 7, to: now) ?? now
			return UsageWeekCalendar.weekStart(for: fallback)
		}
		var earliestDate: Date?
		if let cutoff = policy.cutoff(now: now, calendar: calendar) {
			earliestDate = cutoff
		}
		if let sampleStart = combined?.samples.map(\.start).min() {
			if let current = earliestDate {
				earliestDate = max(current, sampleStart)
			} else {
				earliestDate = sampleStart
			}
		}
		return UsageWeekCalendar.weekStart(for: earliestDate ?? now)
	}

	private func stepWeek(_ delta: Int, earliest: Date) {
		let calendar = Calendar.current
		let current = currentWeekStart
		let candidate = calendar.date(byAdding: .day, value: delta * 7, to: weekStart) ?? weekStart
		guard candidate <= current, candidate >= earliest else { return }
		weekStart = candidate
	}

	private func clampWeekStart() {
		let combined = isLocalAuthorized ? nil : SyncedMacStore.shared.combinedSnapshot(policy: sync.retentionSetting.policy)
		let earliest = earliestWeekStart(for: combined)
		let current = currentWeekStart
		let clamped = min(max(weekStart, earliest), current)
		if clamped != weekStart {
			weekStart = clamped
		}
	}

	private var localWeekInterval: DateInterval? {
		let now = Date()
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: weekStart)
		let end = min(weekEnd, max(now, weekStart))
		var start = weekStart
		if let cutoff = sync.retentionSetting.policy.cutoff(now: now), start < cutoff {
			start = cutoff
		}
		guard start < end else { return nil }
		return DateInterval(start: start, end: end)
	}

	@ViewBuilder
	private var syncedSection: some View {
		let combined = SyncedMacStore.shared.combinedSnapshot(policy: sync.retentionSetting.policy)
		if let combined {
			SyncedDashboardView(combined: combined, sync: sync, period: period, weekStart: effectiveWeekStart(for: combined))
		} else {
			syncedEmptyCard
		}
	}

	private func effectiveWeekStart(for combined: SyncedMacStore.Combined) -> Date {
		let earliest = earliestWeekStart(for: combined)
		return min(max(weekStart, earliest), currentWeekStart)
	}

	private var syncedEmptyCard: some View {
		IOSCard {
			VStack(alignment: .leading, spacing: 12) {
				HStack(alignment: .center, spacing: 10) {
					Label("Synced from Mac", systemImage: "laptopcomputer.and.iphone")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.secondary)
					Spacer(minLength: 8)
					Button {
						Task { _ = await sync.refreshAll() }
					} label: {
						HStack(spacing: 6) {
							if sync.isSyncing {
								ProgressView().controlSize(.mini)
							} else {
								Image(systemName: "arrow.clockwise")
							}
							Text(sync.isSyncing ? "Syncing" : "Refresh")
						}
						.font(.footnote.weight(.semibold))
					}
					.buttonStyle(.bordered)
					.controlSize(.small)
					.disabled(sync.isSyncing)
				}
				HStack(alignment: .top, spacing: 12) {
					Image(systemName: "arrow.triangle.2.circlepath")
						.font(.title2)
						.foregroundStyle(.secondary)
						.frame(width: 28, height: 28)
					VStack(alignment: .leading, spacing: 4) {
						Text("No Mac data synced yet").font(.headline)
						Text("Open Mac Sync to pair with your Mac over Bonjour. Synced snapshots are end-to-end encrypted.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
				}
				if let message = sync.statusMessage {
					Text(message)
						.font(.caption)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
			}
		}
	}

	private var reportCard: some View {
		IOSCard(padding: 0) {
			VStack(alignment: .leading, spacing: 0) {
				HStack(alignment: .top, spacing: 12) {
					VStack(alignment: .leading, spacing: 4) {
						Text("Screen Time Report").font(.headline)
						Text(period == .week ? "Calculated inside the Screen Time report extension for \(UsageWeekCalendar.rangeLabel(startingAt: weekStart))." : "Calculated inside the Screen Time report extension and stays on this iPhone.")
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					Spacer(minLength: 8)
					Button {
						refreshReport()
					} label: {
						Image(systemName: "arrow.clockwise")
							.font(.footnote.weight(.semibold))
					}
					.buttonStyle(.bordered)
					.controlSize(.small)
					.accessibilityLabel("Refresh Report")
				}
				.padding(16)
				Divider()
				if period == .week {
					if let interval = localWeekInterval {
						DeviceActivityReport(.week, filter: DeviceActivityFilter(segment: .daily(during: interval)))
							.frame(height: 680)
							.id("week-\(interval.start.timeIntervalSince1970)-\(interval.end.timeIntervalSince1970)-\(refreshToken)")
					} else {
						Text("No Screen Time data within the retention window for this week.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity, alignment: .leading)
							.padding(16)
					}
				} else {
					DeviceActivityReport(.today, filter: DeviceActivityFilter(segment: .hourly(during: todayInterval)))
						.frame(height: 560)
						.id("day-\(refreshToken)")
				}
			}
		}
	}

	private var thresholdCard: some View {
		IOSCard {
			VStack(alignment: .leading, spacing: 12) {
				Text("Shortcuts Threshold Estimate")
					.font(.headline)
				Text("DeviceActivity threshold callbacks estimate all-application Screen Time for Shortcuts checks. Granularity is \(ThresholdLadder.stepMinutes()) minutes.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				HStack(alignment: .firstTextBaseline) {
					Text("Reached today")
						.font(.subheadline)
						.foregroundStyle(.secondary)
					Spacer()
					Text(ladderReached.map { "\($0) min" } ?? "Not recorded")
						.font(.subheadline.weight(.semibold))
						.monospacedDigit()
				}
				Divider()
				VStack(spacing: 10) {
					Button {
						enableLadder()
					} label: {
						Text(ladderRegistered ? "Refresh Threshold Monitoring" : "Enable Threshold Monitoring")
							.fontWeight(.semibold)
							.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.controlSize(.large)
					Button {
						refreshReport()
					} label: {
						HStack(spacing: 8) {
							Image(systemName: "arrow.clockwise")
							Text("Refresh Report").fontWeight(.semibold)
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.bordered)
					.controlSize(.large)
				}
				if let message = statusMessage {
					Text(message)
						.font(.caption)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
			}
		}
	}

	private var authorizationCard: some View {
		IOSCard {
			VStack(alignment: .leading, spacing: 12) {
				if !hasEntitlement {
					HStack(alignment: .top, spacing: 12) {
						Image(systemName: "exclamationmark.triangle.fill")
							.font(.title3)
							.foregroundStyle(.orange)
							.frame(width: 28, height: 28)
						VStack(alignment: .leading, spacing: 4) {
							Text("Sideload build").font(.headline)
							Text("Screen Time access needs a paid Apple Developer team. This build shows encrypted data synced from your Mac instead.")
								.font(.subheadline)
								.foregroundStyle(.secondary)
								.fixedSize(horizontal: false, vertical: true)
						}
					}
					Text("For iPhone Screen Time data, sign with a paid team and build with scripts/build-ios.sh --family-controls.")
						.font(.caption)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				} else {
					Text("Screen Time Access")
						.font(.headline)
					switch center.authorizationStatus {
					case .notDetermined:
						Text("Allow Screen Time access to show your report and answer Shortcuts checks.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
						Button {
							Task {
								do {
									try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
								} catch {
									authError = error.localizedDescription
								}
							}
						} label: {
							Text("Allow Screen Time Access")
								.fontWeight(.semibold)
								.frame(maxWidth: .infinity)
						}
						.buttonStyle(.borderedProminent)
						.controlSize(.large)
					case .denied:
						Label("Screen Time access is denied", systemImage: "xmark.octagon.fill")
							.font(.subheadline.weight(.medium))
							.foregroundStyle(.red)
						Text("Enable Screen Time in Settings > Screen Time, then return to this app.")
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					case .approved:
						Label("Screen Time access is allowed.", systemImage: "checkmark.seal.fill")
							.font(.subheadline.weight(.medium))
							.foregroundStyle(.green)
						Text("Exact per-application data is not available to the app process on this device. The report above is exact. Shortcuts checks use the threshold estimate.")
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					case .approvedWithDataAccess:
						Label("Data Access is active: exact values and filters are available.", systemImage: "checkmark.seal.fill")
							.font(.subheadline.weight(.medium))
							.foregroundStyle(.green)
					@unknown default:
						Text("Unknown authorization status.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
					if let authError {
						Text(authError)
							.font(.caption)
							.foregroundStyle(.red)
							.fixedSize(horizontal: false, vertical: true)
					}
				}
			}
		}
	}

	private func refreshReport() {
		refreshToken += 1
		Task {
			await IOSUsageRuntime.shared.refreshSnapshot()
			statusMessage = "Snapshot refreshed at \(Date().formatted(date: .omitted, time: .shortened))."
			refreshLocalState()
		}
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
	@ObservedObject private var sync = MacSyncController.shared
	@StateObject private var model = SettingsModel()
	@State private var statuses: [SourceStatus] = []

	var body: some View {
		NavigationStack {
			IOSPage {
				VStack(alignment: .leading, spacing: IOSDesign.sectionSpacing) {
					IOSPageHeader(title: "Settings", subtitle: "Access, automation, and the local HTTP API.")
					screenTimeSection
					retentionSection
					if IOSUsageRuntime.hasFamilyControlsEntitlement {
						thresholdSection
					}
					apiSection
					sourcesSection
				}
			}
			.toolbar(.hidden, for: .navigationBar)
			.task {
				statuses = await IOSUsageRuntime.shared.status()
			}
		}
	}

	private var screenTimeSection: some View {
		let hasEntitlement = IOSUsageRuntime.hasFamilyControlsEntitlement
		return VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Screen Time")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					IOSStatusRow(title: "Family Controls entitlement", value: hasEntitlement ? "Present" : "Missing", valueColor: hasEntitlement ? .green : .orange)
					Divider()
					IOSStatusRow(title: "Authorization", value: IOSUsageRuntime.describe(center.authorizationStatus))
					if !hasEntitlement {
						IOSInfoNote(systemImage: "info.circle", text: "Free Personal Teams cannot sign the Family Controls entitlement. This sideload build runs the app shell, Mac Sync, and synced dashboards. Use the macOS app for Screen Time data, or a paid team with scripts/build-ios.sh --family-controls for iPhone data.")
					} else if center.authorizationStatus == .notDetermined {
						Button {
							Task { try? await AuthorizationCenter.shared.requestAuthorization(for: .individual) }
						} label: {
							Text("Allow Screen Time Access")
								.fontWeight(.semibold)
								.frame(maxWidth: .infinity)
						}
						.buttonStyle(.borderedProminent)
						.controlSize(.large)
					}
					Divider()
					IOSInfoNote(systemImage: "lock.shield", text: "Data Access (exact values and filters) needs the Family Controls App and Website Usage capability and approval. Apple lets customer installs use it only in the EU. Development profiles can use it in other regions.")
				}
			}
		}
	}

	private var retentionSection: some View {
		let policy = sync.retentionSetting.policy
		return VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "History Retention")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					HStack(alignment: .center, spacing: 12) {
						Text("Keep history").font(.subheadline)
						Spacer(minLength: 8)
						Picker("Keep history", selection: Binding(get: { sync.retentionSetting.policy }, set: { newValue in
							sync.setRetention(newValue)
						})) {
							ForEach(RetentionPolicy.allCases) { option in
								Text(option.title).tag(option)
							}
						}
						.labelsHidden()
						.pickerStyle(.menu)
					}
					Divider()
					IOSInfoNote(systemImage: "clock.arrow.circlepath", text: "\(policy.detail) Limits how far back Libre Screen Time reads Screen Time history and syncs it to your Mac or iPhone. Changes sync on the next Mac Sync.")
				}
			}
		}
	}

	private var thresholdSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Shortcuts Threshold Estimate")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					HStack(alignment: .center, spacing: 12) {
						Text("Granularity").font(.subheadline)
						Spacer(minLength: 8)
						Picker("Granularity", selection: $model.stepMinutes) {
							Text("5 minutes").tag(5)
							Text("10 minutes").tag(10)
							Text("15 minutes").tag(15)
							Text("30 minutes").tag(30)
						}
						.labelsHidden()
						.pickerStyle(.menu)
					}
					Divider()
					Button {
						model.enableLadder()
					} label: {
						HStack(spacing: 8) {
							Image(systemName: "checkmark.circle")
							Text("Enable Threshold Monitoring").fontWeight(.semibold)
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.controlSize(.large)
					Button(role: .destructive) {
						model.disableLadder()
					} label: {
						HStack(spacing: 8) {
							Image(systemName: "stop.circle")
							Text("Disable Threshold Monitoring").fontWeight(.semibold)
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.bordered)
					.controlSize(.large)
					if let message = model.message {
						Text(message)
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
				}
			}
		}
	}

	private var apiSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Local HTTP API")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					Toggle("Run HTTP API while the app is open", isOn: Binding(get: { model.serverRunning }, set: { newValue in
						if newValue { model.startServer() } else { model.stopServer() }
					}))
					.font(.subheadline)
					Divider()
					IOSField(title: "Port", text: $model.port, keyboardType: .numberPad)
					IOSField(title: "Optional bearer token", text: $model.token, autocapitalization: .never, autocorrectionDisabled: true)
					if let serverError = model.serverError {
						Text(serverError)
							.font(.caption)
							.foregroundStyle(.red)
							.fixedSize(horizontal: false, vertical: true)
					}
					IOSInfoNote(systemImage: "wifi", text: "The API listens on all local interfaces at http://<iphone-ip>:\(model.port). Keep it on trusted networks only.")
				}
			}
		}
	}

	private var sourcesSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Sources")
			IOSCard {
				if statuses.isEmpty {
					IOSInfoNote(systemImage: "tray", text: "No sources are available yet.")
				} else {
					VStack(alignment: .leading, spacing: 12) {
						ForEach(Array(statuses.enumerated()), id: \.element.id) { index, source in
							if index > 0 {
								Divider()
							}
							VStack(alignment: .leading, spacing: 3) {
								HStack(alignment: .firstTextBaseline, spacing: 8) {
									Circle()
										.fill(source.readable ? Color.green : Color.orange)
										.frame(width: 7, height: 7)
										.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
									Text(source.id)
										.font(.footnote.weight(.semibold).monospaced())
									Spacer(minLength: 8)
									if let count = source.recordCount {
										Text("\(count) records")
											.font(.caption2)
											.foregroundStyle(.secondary)
											.monospacedDigit()
									}
								}
								Text(source.note.isEmpty ? source.path : source.note)
									.font(.caption)
									.foregroundStyle(.secondary)
									.fixedSize(horizontal: false, vertical: true)
							}
						}
					}
				}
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
			IOSPage {
				VStack(alignment: .leading, spacing: IOSDesign.sectionSpacing) {
					IOSPageHeader(title: "Mac Sync", subtitle: "Pair with your Mac over Bonjour. Every snapshot stays end-to-end encrypted.")
					pairedMacsSection
					discoverSection
					manualSection
					encryptionSection
					if let message = controller.statusMessage {
						statusCard(message)
					}
				}
			}
			.toolbar(.hidden, for: .navigationBar)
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

	private var pairedMacsSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Paired Macs")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					if controller.pairedMacs.isEmpty {
						HStack(alignment: .top, spacing: 12) {
							Image(systemName: "laptopcomputer.and.iphone")
								.font(.title3)
								.foregroundStyle(.secondary)
								.frame(width: 28, height: 28)
							VStack(alignment: .leading, spacing: 4) {
								Text("No paired Macs yet").font(.headline)
								Text("On your Mac, open Libre Screen Time, turn on iPhone Sync, click Show Pairing Code, then find and pair the Mac here.")
									.font(.subheadline)
									.foregroundStyle(.secondary)
									.fixedSize(horizontal: false, vertical: true)
							}
						}
					} else {
						VStack(alignment: .leading, spacing: 12) {
							ForEach(Array(controller.pairedMacs.enumerated()), id: \.element.id) { index, mac in
								if index > 0 {
									Divider()
								}
								pairedMacRow(mac)
							}
						}
						Divider()
					}
					Button {
						Task { _ = await controller.refreshAll() }
					} label: {
						HStack(spacing: 8) {
							if controller.isSyncing {
								ProgressView().controlSize(.small).tint(.white)
							} else {
								Image(systemName: "arrow.clockwise")
							}
							Text("Refresh Sync").fontWeight(.semibold)
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.controlSize(.large)
					.disabled(controller.pairedMacs.isEmpty || controller.isSyncing)
				}
			}
		}
	}

	private func pairedMacRow(_ mac: PairedMac) -> some View {
		HStack(alignment: .center, spacing: 12) {
			Image(systemName: "laptopcomputer")
				.font(.body)
				.foregroundStyle(Color.accentColor)
				.frame(width: 30, height: 30)
				.background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
			VStack(alignment: .leading, spacing: 2) {
				Text(mac.name)
					.font(.subheadline.weight(.semibold))
					.lineLimit(1)
				Text(mac.lastSyncedAt.map { "Last synced \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not synced yet")
					.font(.caption)
					.foregroundStyle(.secondary)
				if let address = mac.manualAddress {
					Text(address)
						.font(.caption2.monospaced())
						.foregroundStyle(.secondary)
						.lineLimit(1)
				}
			}
			Spacer(minLength: 8)
			Button("Remove", role: .destructive) {
				controller.remove(mac)
			}
			.font(.footnote.weight(.semibold))
			.buttonStyle(.bordered)
			.controlSize(.small)
		}
	}

	private var discoverSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Find a Mac on This Network")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					Button {
						Task { await controller.discover() }
					} label: {
						HStack(spacing: 8) {
							if controller.isDiscovering {
								ProgressView().controlSize(.small)
							} else {
								Image(systemName: "wifi")
							}
							Text(controller.isDiscovering ? "Finding Macs…" : "Find Macs").fontWeight(.semibold)
						}
						.frame(maxWidth: .infinity)
					}
					.buttonStyle(.bordered)
					.controlSize(.large)
					.disabled(controller.isDiscovering)
					if controller.discovered.isEmpty {
						IOSInfoNote(systemImage: "antenna.radiowaves.left.and.right", text: "Make sure iPhone Sync is on in the Mac app and both devices are on the same Wi-Fi network.")
					} else {
						Divider()
						VStack(alignment: .leading, spacing: 12) {
							ForEach(Array(controller.discovered.enumerated()), id: \.element.id) { index, mac in
								if index > 0 {
									Divider()
								}
								HStack(alignment: .center, spacing: 12) {
									VStack(alignment: .leading, spacing: 2) {
										Text(mac.name)
											.font(.subheadline.weight(.semibold))
											.lineLimit(1)
										Text(mac.info.pairingAvailable ? "Ready to pair" : "Tap Pair, then enter the 6-digit code shown on the Mac")
											.font(.caption)
											.foregroundStyle(.secondary)
											.fixedSize(horizontal: false, vertical: true)
									}
									Spacer(minLength: 8)
									Button("Pair") {
										pairingCode = ""
										pairingTarget = mac
										Task { await controller.requestPairing(for: mac) }
									}
									.font(.footnote.weight(.semibold))
									.buttonStyle(.borderedProminent)
									.controlSize(.small)
									.disabled(controller.isSyncing)
								}
							}
						}
					}
				}
			}
		}
	}

	private var manualSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Pair Manually")
			IOSCard {
				VStack(alignment: .leading, spacing: 12) {
					IOSField(title: "Mac address (host:port)", text: $manualAddress, autocapitalization: .never, autocorrectionDisabled: true)
					IOSField(title: "6-digit pairing code", text: $manualCode, keyboardType: .numberPad)
					Button {
						let address = manualAddress
						let code = manualCode
						Task {
							await controller.pairManual(address: address, code: code)
							manualCode = ""
						}
					} label: {
						Text("Pair Manually")
							.fontWeight(.semibold)
							.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.controlSize(.large)
					.disabled(manualAddress.isEmpty || manualCode.isEmpty || controller.isSyncing)
					IOSInfoNote(systemImage: "info.circle", text: "Use this when Bonjour is blocked on the network. Enter the Mac IP address and port \(LibreScreenTimeVersion.defaultSyncPort), for example 192.168.1.20:\(LibreScreenTimeVersion.defaultSyncPort).")
				}
			}
		}
	}

	private var encryptionSection: some View {
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Encryption")
			IOSCard {
				IOSInfoNote(systemImage: "lock.shield", text: "All sync traffic is end-to-end encrypted with X25519 key agreement and AES-GCM. The Mac serves only encrypted sync endpoints, so pairing and sync are safe on public Wi-Fi. Bonjour reveals the Mac service name on the local network.", color: .green)
			}
		}
	}

	private func statusCard(_ message: String) -> some View {
		IOSCard {
			HStack(alignment: .top, spacing: 10) {
				Image(systemName: "info.circle")
					.font(.footnote)
					.foregroundStyle(.secondary)
					.frame(width: 18)
				Text(message)
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
	}
}
