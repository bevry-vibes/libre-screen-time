import Foundation
import SwiftUI
import AppKit
import LibreScreenTimeCore

@MainActor
final class AppModel: ObservableObject {
	@Published var report: UsageReport?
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

	private let service = MacUsageService()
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
		let usageService = MacUsageService()
		self.serverPort = savedPort
		self.serverToken = savedToken
		self.serverEnabled = savedServerEnabled
		self.syncEnabled = savedSyncEnabled
		self.syncServiceName = "Libre Screen Time - \(hostName)"
		self.syncService = MacSyncService(
			stateURL: LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("sync-state.json"),
			snapshotProvider: { days, macPublicKey in
				let current = Date()
				let calendar = Calendar.current
				let clampedDays = max(1, min(days, SyncCrypto.maxDays))
				let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -(clampedDays - 1), to: current) ?? current)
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
				return SyncSnapshotPayload(generatedAt: current, macDeviceID: macDeviceID, macName: localName, snapshot: snapshot)
			}
		)
		self.pairedPhones = syncService.phones()
		syncService.setPairingRequestHandler { [weak self] in
			Task { @MainActor in
				self?.handleRemotePairingRequest()
			}
		}
	}

	isolated deinit {
		syncTimer?.invalidate()
		permissionTimer?.invalidate()
	}

	var menuBarTitle: String {
		guard let report else { return "Screen Time" }
		return TimeSupport.formatDuration(report.totalSeconds) + (report.totalIsEstimate ? "~" : "")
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
			let query = UsageQuery.today(now: now)
			let report = try await service.report(for: query)
			self.report = report
			self.devices = try await service.devices()
			self.sources = await service.status()
			self.errorMessage = nil
			self.lastUpdated = now
			if let snapshot = try? service.makeSnapshot(in: DateInterval(start: query.start, end: query.end)) {
				try? SnapshotStore.write(snapshot, to: LibreScreenTimePaths.defaultSnapshotURL())
			}
		} catch {
			self.report = nil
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
