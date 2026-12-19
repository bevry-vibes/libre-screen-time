import Foundation
import SwiftUI
import AppKit
import LibreScreenTimeCore

@MainActor
final class AppModel: ObservableObject {
	@Published var report: UsageReport?
	@Published var todayReport: UsageReport?
	@Published var weekReport: UsageWeekReport?
	@Published var viewMode: UsagePeriod = .day
	@Published var weekStart: Date = UsageWeekCalendar.weekStart(for: Date())
	@Published var earliestWeekStart: Date?
	@Published var retentionPolicy: RetentionPolicy = .unlimited
	@Published var devices: [DeviceInfo] = []
	@Published var sources: [SourceStatus] = []
	@Published var folders: [PermissionFolder] = MacPermissions.folders()
	@Published var errorMessage: String?
	@Published var isLoading = false
	@Published var lastUpdated: Date?
	@Published var serverRunning = false
	@Published var serverError: String?
	@Published var serverEnabled: Bool {
		didSet { UserDefaults.standard.set(serverEnabled, forKey: "serverEnabled") }
	}
	@Published var serverPort: String {
		didSet { UserDefaults.standard.set(serverPort, forKey: "serverPort") }
	}
	@Published var serverToken: String {
		didSet { UserDefaults.standard.set(serverToken, forKey: "serverToken") }
	}
	@Published var syncEnabled: Bool {
		didSet { UserDefaults.standard.set(syncEnabled, forKey: "syncEnabled") }
	}
	@Published var syncRunning = false
	@Published var syncError: String?
	@Published var pairingCode: PairingCodeInfo?
	@Published var pairedPhones: [PairedPhone] = []

	let syncPort = SyncCrypto.syncPort
	let syncServiceName: String

	private let service: MacUsageService
	private let retentionStore: RetentionStore
	private let syncService: MacSyncService
	private var server: HTTPServer?
	private var syncServer: HTTPServer?
	private var didBootstrap = false
	private var syncTimer: Timer?
	private var permissionTimer: Timer?

	init() {
		let savedPort = UserDefaults.standard.string(forKey: "serverPort") ?? String(LibreScreenTimeVersion.defaultHTTPPort)
		let savedToken = UserDefaults.standard.string(forKey: "serverToken") ?? ""
		let savedServerEnabled = (UserDefaults.standard.object(forKey: "serverEnabled") as? Bool) ?? true
		let savedSyncEnabled = (UserDefaults.standard.object(forKey: "syncEnabled") as? Bool) ?? true
		let hostName = Host.current().localizedName ?? "Mac"
		let retentionStore = RetentionStore()
		let service = MacUsageService(retention: retentionStore)
		let usageService = MacUsageService(retention: retentionStore)
		self.serverPort = savedPort
		self.serverToken = savedToken
		self.serverEnabled = savedServerEnabled
		self.syncEnabled = savedSyncEnabled
		self.syncServiceName = "Libre Screen Time - \(hostName)"
		self.retentionStore = retentionStore
		self.service = service
		self.retentionPolicy = retentionStore.policy()
		self.syncService = MacSyncService(
			stateURL: LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("sync-state.json"),
			retentionStore: retentionStore,
			snapshotProvider: { retention, macPublicKey in
				let current = Date()
				let calendar = Calendar.current
				let start = retention.cutoff(now: current, calendar: calendar) ?? Date(timeIntervalSince1970: 0)
				let collection = try usageService.collect(in: DateInterval(start: start, end: current))
				let macDeviceID = "mac-" + String(macPublicKey.filter { $0.isLetter || $0.isNumber }.prefix(8))
				let localName = Host.current().localizedName ?? "Mac"
				var samples = collection.samples
				for index in samples.indices where samples[index].deviceID == DeviceInfo.localID {
					samples[index].deviceID = macDeviceID
					samples[index].deviceName = localName
					samples[index].deviceModel = "Mac"
				}
				var devices = collection.devices.map { device -> DeviceInfo in
					if device.id == DeviceInfo.localID {
						return DeviceInfo(id: macDeviceID, name: localName, model: "Mac", platform: "macOS", isLocal: false)
					}
					return device
				}
				if !devices.contains(where: { $0.id == macDeviceID }) {
					devices.insert(DeviceInfo(id: macDeviceID, name: localName, model: "Mac", platform: "macOS", isLocal: false), at: 0)
				}
				let snapshot = UsageSnapshotFile(generatedAt: current, samples: samples, devices: devices, sources: collection.sources, notes: collection.notes)
				return SyncSnapshotPayload(generatedAt: current, macDeviceID: macDeviceID, macName: localName, snapshot: snapshot, retention: retentionStore.setting())
			}
		)
		self.pairedPhones = syncService.phones()
		syncService.setPairingRequestHandler { [weak self] in
			Task { @MainActor in
				self?.handleRemotePairingRequest()
			}
		}
		syncService.setRetentionChangedHandler { [weak self] in
			Task { @MainActor in
				await self?.handleRemoteRetentionChange()
			}
		}
	}

	isolated deinit {
		syncTimer?.invalidate()
		permissionTimer?.invalidate()
	}

	var menuBarTitle: String {
		guard let todayReport = todayReport ?? report else { return "Screen Time" }
		return TimeSupport.formatDuration(todayReport.totalSeconds) + (todayReport.totalIsEstimate ? "~" : "")
	}

	var currentWeekStart: Date {
		UsageWeekCalendar.weekStart(for: Date())
	}

	var missingRequiredFolders: [PermissionFolder] {
		folders.filter { $0.required && !$0.readable }
	}

	var needsPermissionSetup: Bool {
		!missingRequiredFolders.isEmpty
	}

	var requiredFolderPaths: [String] {
		folders.filter(\.required).map(\.path)
	}

	var serverURL: String {
		"http://127.0.0.1:\(serverPort)"
	}

	var mcpConfig: String {
		let binary = Bundle.main.bundlePath + "/Contents/Helpers/libre-screen-time"
		return """
		{
		  "mcpServers": {
		    "libre-screen-time": {
		      "command": "\(binary)",
		      "args": ["mcp"]
		    }
		  }
		}
		"""
	}

	func bootstrap() async {
		guard !didBootstrap else { return }
		didBootstrap = true
		folders = MacPermissions.folders()
		await refresh()
		if serverEnabled && !serverRunning {
			startServer()
		}
		if syncEnabled && !syncRunning {
			startSyncServer()
		}
		startPermissionPolling()
	}

	func refresh() async {
		isLoading = true
		defer { isLoading = false }
		folders = MacPermissions.folders()
		do {
			let now = Date()
			let latestPolicy = retentionStore.policy()
			if latestPolicy != retentionPolicy {
				retentionPolicy = latestPolicy
				earliestWeekStart = nil
			}
			let todayQuery = UsageQuery.today(now: now)
			let today = try await service.report(for: todayQuery)
			self.todayReport = today
			if viewMode == .week {
				let currentWeek = UsageWeekCalendar.weekStart(for: now)
				if earliestWeekStart == nil {
					earliestWeekStart = UsageWeekCalendar.weekStart(for: service.oldestRetainedDay(now: now) ?? now)
				}
				let earliest = earliestWeekStart ?? currentWeek
				var start = min(weekStart, currentWeek)
				if start < earliest { start = earliest }
				weekStart = start
				let weekEnd = UsageWeekCalendar.weekEnd(startingAt: start)
				let queryEnd = min(weekEnd, now)
				let weekQuery = queryEnd > start ? UsageQuery(start: start, end: queryEnd) : UsageQuery(start: start, end: start)
				let week = try await service.weekReport(for: weekQuery, weekStart: start)
				self.weekReport = week
				self.report = week.report
			} else {
				self.weekReport = nil
				self.report = today
			}
			self.devices = try await service.devices()
			self.sources = await service.status()
			self.errorMessage = nil
			self.lastUpdated = now
			if let snapshot = try? service.makeSnapshot(in: DateInterval(start: todayQuery.start, end: todayQuery.end)) {
				try? SnapshotStore.write(snapshot, to: LibreScreenTimePaths.defaultSnapshotURL())
			}
		} catch {
			self.report = nil
			self.weekReport = nil
			self.errorMessage = error.localizedDescription
			self.sources = await service.status()
		}
		folders = MacPermissions.folders()
		pairedPhones = syncService.phones()
		refreshPairingState()
		if needsPermissionSetup {
			startPermissionPolling()
		}
	}

	func setViewMode(_ mode: UsagePeriod) async {
		guard viewMode != mode else { return }
		viewMode = mode
		if mode == .week {
			earliestWeekStart = nil
			weekStart = min(weekStart, currentWeekStart)
		} else {
			weekReport = nil
		}
		await refresh()
	}

	func stepWeek(_ delta: Int) async {
		guard viewMode == .week else { return }
		let calendar = Calendar.current
		let candidate = calendar.date(byAdding: .day, value: delta * 7, to: weekStart) ?? weekStart
		let currentWeek = currentWeekStart
		let earliest = earliestWeekStart ?? currentWeek
		guard candidate <= currentWeek, candidate >= earliest else { return }
		weekStart = candidate
		await refresh()
	}

	func setRetention(_ policy: RetentionPolicy) async {
		do {
			let setting = try retentionStore.setPolicy(policy)
			retentionPolicy = setting.policy
		} catch {
			self.errorMessage = "Could not save retention: \(error.localizedDescription)"
			return
		}
		earliestWeekStart = nil
		if viewMode == .week {
			weekStart = min(weekStart, currentWeekStart)
		}
		await refresh()
	}

	private func handleRemoteRetentionChange() async {
		let latest = retentionStore.policy()
		if latest != retentionPolicy {
			retentionPolicy = latest
			earliestWeekStart = nil
		}
		if viewMode == .week {
			weekStart = min(weekStart, currentWeekStart)
		}
		await refresh()
	}

	private func startPermissionPolling() {
		guard permissionTimer == nil else { return }
		permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
			Task { @MainActor in
				self?.pollPermissions()
			}
		}
	}

	private func pollPermissions() {
		guard !isLoading else { return }
		let latest = MacPermissions.folders()
		folders = latest
		guard !latest.contains(where: { $0.required && !$0.readable }) else { return }
		permissionTimer?.invalidate()
		permissionTimer = nil
		if needsPermissionSetup || report == nil || errorMessage != nil {
			Task { await refresh() }
		}
	}

	func setServerEnabled(_ enabled: Bool) {
		serverEnabled = enabled
		if enabled {
			startServer()
		} else {
			stopServer()
		}
	}

	func startServer() {
		stopServer()
		serverError = nil
		guard let port = UInt16(serverPort), port > 0 else {
			serverError = "Enter a port between 1 and 65535."
			serverRunning = false
			return
		}
		let token = serverToken.trimmingCharacters(in: .whitespacesAndNewlines)
		let router = HTTPRouter(provider: service, token: token.isEmpty ? nil : token)
		let server = HTTPServer(router: router, host: "127.0.0.1", port: port)
		do {
			try server.start()
			self.server = server
			serverRunning = true
		} catch {
			serverError = error.localizedDescription
			serverRunning = false
		}
	}

	func stopServer() {
		server?.stop()
		server = nil
		serverRunning = false
	}

	func setSyncEnabled(_ enabled: Bool) {
		syncEnabled = enabled
		if enabled {
			startSyncServer()
		} else {
			stopSyncServer()
		}
	}

	func startSyncServer() {
		stopSyncServer()
		syncError = nil
		let syncService = self.syncService
		let server = HTTPServer(
			handler: { request in await syncService.respond(to: request) },
			host: "0.0.0.0",
			port: syncPort,
			bonjourServiceName: syncServiceName
		)
		do {
			try server.start()
			self.syncServer = server
			syncRunning = true
			pairedPhones = syncService.phones()
		} catch {
			syncError = error.localizedDescription
			syncRunning = false
		}
	}

	func stopSyncServer() {
		syncServer?.stop()
		syncServer = nil
		syncRunning = false
		pairingCode = nil
		syncService.cancelPairing()
		if let syncTimer {
			syncTimer.invalidate()
			self.syncTimer = nil
		}
	}

	func showPairingCode() {
		pairingCode = syncService.startPairing()
		pairedPhones = syncService.phones()
		startSyncTimer()
	}

	private func handleRemotePairingRequest() {
		guard syncRunning else { return }
		if let active = syncService.activePairingCode() {
			pairingCode = active
		} else {
			pairingCode = syncService.startPairing()
		}
		pairedPhones = syncService.phones()
		startSyncTimer()
		PairingWindowController.shared.show(model: self)
	}

	private func startSyncTimer() {
		syncTimer?.invalidate()
		syncTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
			Task { @MainActor in
				self?.refreshPairingState()
			}
		}
	}

	func cancelPairingCode() {
		syncService.cancelPairing()
		pairingCode = nil
		syncTimer?.invalidate()
		syncTimer = nil
	}

	func refreshPairingState() {
		pairedPhones = syncService.phones()
		if let active = syncService.activePairingCode() {
			pairingCode = active
		} else if pairingCode != nil {
			pairingCode = nil
			syncTimer?.invalidate()
			syncTimer = nil
		}
	}

	func removePhone(_ phone: PairedPhone) {
		syncService.removePhone(iphonePublicKey: phone.iphonePublicKey)
		pairedPhones = syncService.phones()
	}

	func renameDevice(id: String, to name: String) async {
		do {
			try service.setDeviceAlias(name, for: id)
		} catch {
			self.errorMessage = "Could not save the device name: \(error.localizedDescription)"
			return
		}
		await refresh()
	}

	func openFilesAndFoldersSettings() {
		// Probe the folders first so access state is fresh before opening Files & Folders.
		folders = MacPermissions.folders()
		if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders") {
			NSWorkspace.shared.open(url)
		}
	}

	func openShortcuts() {
		if let url = URL(string: "shortcuts://") {
			NSWorkspace.shared.open(url)
		}
	}

	func copyToPasteboard(_ text: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
	}
}
