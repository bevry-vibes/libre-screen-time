import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct RouterAndMCPTests {
	func provider() -> FakeProvider {
		let samples = [
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(id: "com.example.phone", name: "Phone App", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", device: "phone-1", deviceName: "Test iPhone"),
		]
		var devices = [
			DeviceInfo(id: DeviceInfo.localID, name: "Test Mac", model: "Mac", platform: "macOS", isLocal: true),
			DeviceInfo(id: "phone-1", name: "Test iPhone", model: "iPhone", platform: "iOS", isLocal: false),
		]
		_ = devices
		return FakeProvider(
			samples: samples,
			devices: devices,
			sources: [SourceStatus(id: "test", path: "/tmp", available: true, readable: true, recordCount: 3)],
			suggestionsValue: UsageSuggestions(
				devices: [UsageSuggestion(id: "local", name: "Test Mac", detail: "macOS")],
				applications: [UsageSuggestion(id: "com.apple.Safari", name: "Safari")],
				websites: [UsageSuggestion(id: "github.com", name: "github.com")]
			)
		)
	}

	@Test func routerServesHealthUsageAndCheck() async throws {
		let router = HTTPRouter(provider: provider())
		let health = await router.respond(to: HTTPRequest(method: "GET", path: "/health"))
		#expect(health.status == 200)
		let healthJSON = try JSONSerialization.jsonObject(with: health.body) as? [String: Any]
		#expect(healthJSON?["status"] as? String == "ok")

		let usage = await router.respond(to: HTTPRequest(method: "GET", path: "/v1/usage", query: ["date": "2026-12-19", "include_synced": "false", "applications": "Safari"]))
		#expect(usage.status == 200)
		let decoder = JSONCoding.decoder()
		let report = try decoder.decode(UsageReport.self, from: usage.body)
		#expect(abs(report.totalSeconds - 3600) < 0.001)

		let text = await router.respond(to: HTTPRequest(method: "GET", path: "/v1/usage", query: ["date": "2026-12-19", "format": "text"]))
		#expect(text.status == 200)
		#expect(String(decoding: text.body, as: UTF8.self).contains("Total:"))

		let body = Data("{\"date\":\"2026-12-19\",\"threshold_minutes\":30,\"device\":\"local\"}".utf8)
		let check = await router.respond(to: HTTPRequest(method: "POST", path: "/v1/check", headers: ["content-type": "application/json"], body: body))
		#expect(check.status == 200)
		let checkReport = try decoder.decode(UsageReport.self, from: check.body)
		#expect(checkReport.threshold?.exceeded == true)
		#expect(checkReport.threshold?.thresholdSeconds == 1800)

		let bad = await router.respond(to: HTTPRequest(method: "POST", path: "/v1/check", body: Data("{}".utf8)))
		#expect(bad.status == 400)
		let missing = await router.respond(to: HTTPRequest(method: "GET", path: "/v1/unknown"))
		#expect(missing.status == 404)
	}

	@Test func routerRequiresBearerTokenWhenConfigured() async {
		let router = HTTPRouter(provider: provider(), token: "secret")
		let denied = await router.respond(to: HTTPRequest(method: "GET", path: "/v1/devices"))
		#expect(denied.status == 401)
		let allowed = await router.respond(to: HTTPRequest(method: "GET", path: "/v1/devices", headers: ["authorization": "Bearer secret"]))
		#expect(allowed.status == 200)
		let health = await router.respond(to: HTTPRequest(method: "GET", path: "/health"))
		#expect(health.status == 200)
	}

	@Test func mcpInitializeListAndCall() async throws {
		let handler = MCPHandler(provider: provider())
		let initResponse = await handler.handle(Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{}}".utf8))
		let initObject = try JSONSerialization.jsonObject(with: initResponse!) as? [String: Any]
		let initResult = initObject?["result"] as? [String: Any]
		#expect((initResult?["serverInfo"] as? [String: Any])?["name"] as? String == "libre-screen-time")

		let notification = await handler.handle(Data("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}".utf8))
		#expect(notification == nil)

		let listResponse = await handler.handle(Data("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}".utf8))
		let listObject = try JSONSerialization.jsonObject(with: listResponse!) as? [String: Any]
		let tools = (listObject?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
		let names = (tools ?? []).compactMap { $0["name"] as? String }
		#expect(names.contains("get_screen_time"))
		#expect(names.contains("check_screen_time"))

		let callBody = "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"check_screen_time\",\"arguments\":{\"date\":\"2026-12-19\",\"threshold_minutes\":30,\"applications\":[\"Safari\"]}}}"
		let callResponse = await handler.handle(Data(callBody.utf8))
		let callObject = try JSONSerialization.jsonObject(with: callResponse!) as? [String: Any]
		let result = callObject?["result"] as? [String: Any]
		let structured = result?["structuredContent"] as? [String: Any]
		#expect(structured?["exceeded"] as? Bool == true)
		#expect(structured?["certainty"] as? String == "exact")

		let unknown = await handler.handle(Data("{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"unknown/method\"}".utf8))
		let unknownObject = try JSONSerialization.jsonObject(with: unknown!) as? [String: Any]
		#expect((unknownObject?["error"] as? [String: Any])?["code"] as? Int == -32601)
	}

	@Test func mcpReportsProviderErrorsAsToolErrors() async throws {
		let handler = MCPHandler(provider: FakeProvider(error: .fullDiskAccessRequired(["/protected"])))
		let body = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"get_screen_time\",\"arguments\":{}}}"
		let response = await handler.handle(Data(body.utf8))
		let object = try JSONSerialization.jsonObject(with: response!) as? [String: Any]
		let result = object?["result"] as? [String: Any]
		#expect(result?["isError"] as? Bool == true)
	}
}
