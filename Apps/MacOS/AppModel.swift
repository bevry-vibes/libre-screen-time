import Foundation
import SwiftUI
import AppKit
import OpenScreenTimeCore

@MainActor
final class AppModel: ObservableObject {
	@Published var report: UsageReport?
	@Published var devices: [DeviceInfo] = []
	@Published var sources: [SourceStatus] = []
	@Published var errorMessage: String?
	@Published var isLoading = false
	@Published var lastUpdated: Date?
	@Published var serverRunning = false
	@Published var serverError: String?
	@Published var serverPort: String {
		didSet { UserDefaults.standard.set(serverPort, forKey: "serverPort") }
	}
	@Published var serverToken: String {
		didSet { UserDefaults.standard.set(serverToken, forKey: "serverToken") }
	}

	private let service = MacUsageService()
	private var server: HTTPServer?

	init() {
		serverPort = UserDefaults.standard.string(forKey: "serverPort") ?? String(OpenScreenTimeVersion.defaultHTTPPort)
		serverToken = UserDefaults.standard.string(forKey: "serverToken") ?? ""
	}

	var menuBarTitle: String {
		guard let report else { return "Screen Time" }
		return TimeSupport.formatDuration(report.totalSeconds) + (report.totalIsEstimate ? "~" : "")
	}

	var needsFullDiskAccess: Bool {
		guard let errorMessage else { return false }
		return errorMessage.localizedCaseInsensitiveContains("Full Disk Access")
	}

	var serverURL: String {
		"http://127.0.0.1:\(serverPort)"
	}

	var mcpConfig: String {
		let binary = Bundle.main.bundlePath + "/Contents/Helpers/open-screentime"
		return """
		{
		  "mcpServers": {
		    "open-screentime": {
		      "command": "\(binary)",
		      "args": ["mcp"]
		    }
		  }
		}
		"""
	}

	func refresh() async {
		isLoading = true
		defer { isLoading = false }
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
				try? SnapshotStore.write(snapshot, to: OpenScreenTimePaths.defaultSnapshotURL())
			}
		} catch {
			self.errorMessage = error.localizedDescription
			self.sources = await service.status()
		}
	}

	func startServer() {
		stopServer()
		serverError = nil
		guard let port = UInt16(serverPort), port > 0 else {
			serverError = "Enter a port between 1 and 65535."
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
