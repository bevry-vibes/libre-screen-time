import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct APIClientTests {
	@Test func clientTalksToLocalServerAndMCPProxy() async throws {
		let samples = [
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
		]
		let provider = FakeProvider(
			samples: samples,
			devices: [DeviceInfo(id: DeviceInfo.localID, name: "Test Mac", model: "Mac", platform: "macOS", isLocal: true)],
			sources: [SourceStatus(id: "test", path: "/tmp", available: true, readable: true)]
		)
		let port: UInt16 = 47391
		let router = HTTPRouter(provider: provider, token: "secret")
		let server = HTTPServer(router: router, host: "127.0.0.1", port: port)
		try server.start()
		defer { server.stop() }

		let baseURL = URL(string: "http://127.0.0.1:\(port)")!
		let client = APIClient(baseURL: baseURL, token: "secret")
		var available = false
		for _ in 0..<30 {
			if await client.isAvailable() {
				available = true
				break
			}
			try await Task.sleep(for: .milliseconds(100))
		}
		#expect(available)

		let report = try await client.fetchReport(path: "/v1/check", queryItems: [
			URLQueryItem(name: "date", value: "2026-12-19"),
			URLQueryItem(name: "threshold_minutes", value: "30"),
		])
		#expect(report.threshold?.exceeded == true)
		#expect(abs(report.totalSeconds - 3600) < 0.001)

		let mcpResponse = await client.mcp(Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}".utf8))
		let mcpObject = try JSONSerialization.jsonObject(with: mcpResponse!) as? [String: Any]
		#expect((mcpObject?["result"] as? [String: Any])?["tools"] != nil)

		let health = try await client.fetchJSON(path: "/health")
		#expect(!health.isEmpty)

		let wrongToken = APIClient(baseURL: baseURL, token: "wrong")
		do {
			_ = try await wrongToken.fetchJSON(path: "/v1/devices")
			Issue.record("Expected an unauthorized error")
		} catch {
			#expect(error.localizedDescription.contains("Unauthorized"))
		}
	}

	@Test func permissionFoldersReportReadability() throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("lst-perm-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Biome/streams/restricted"), withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Application Support/Knowledge"), withIntermediateDirectories: true)
		let folders = MacPermissions.folders(home: home)
		let required = folders.filter(\.required)
		#expect(required.count == 2)
		#expect(required.map(\.id) == ["biome", "knowledge"])
		#expect(required[0].relativePath == "Library/Biome")
		#expect(required.allSatisfy { $0.readable })
		#expect(required.allSatisfy { $0.exists })
		#expect(MacPermissions.missingRequiredFolders(home: home).isEmpty)
	}
}
