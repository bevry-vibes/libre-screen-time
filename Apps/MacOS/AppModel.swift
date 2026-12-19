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

	private let service = MacUsageService()
	private var server: HTTPServer?
	private var didBootstrap = false

	init() {
		serverPort = UserDefaults.standard.string(forKey: "serverPort") ?? String(LibreScreenTimeVersion.defaultHTTPPort)
		serverToken = UserDefaults.standard.string(forKey: "serverToken") ?? ""
		if let saved = UserDefaults.standard.object(forKey: "serverEnabled") as? Bool {
			serverEnabled = saved
		} else {
			serverEnabled = true
		}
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

	func openFullDiskAccessSettings() {
		if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
			NSWorkspace.shared.open(url)
		}
	}

	func openFilesAndFoldersSettings() {
		if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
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
