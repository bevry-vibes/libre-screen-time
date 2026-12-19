import Foundation

public struct MCPHandler: Sendable {
	public let provider: any UsageReporting
	public let version: String

	public init(provider: any UsageReporting, version: String = LibreScreenTimeVersion.string) {
		self.provider = provider
		self.version = version
	}

	public func handle(_ data: Data) async -> Data? {
		guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
			return encodeResponse(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
		}
		let id = object["id"]
		guard let method = object["method"] as? String else {
			return encodeResponse(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": -32600, "message": "Invalid Request"]])
		}
		if id == nil {
			// Notification: no response.
			return nil
		}
		let params = object["params"] as? [String: Any] ?? [:]
		switch method {
		case "initialize":
			let result: [String: Any] = [
				"protocolVersion": "2025-06-18",
				"capabilities": [
					"tools": ["listChanged": false],
				],
				"serverInfo": ["name": "libre-screen-time", "version": version],
				"instructions": "Read macOS and iOS Screen Time usage. Tools: get_screen_time, check_screen_time, list_apps, list_websites, list_devices, get_status. All data stays on this device.",
			]
			return encodeResponse(["jsonrpc": "2.0", "id": id!, "result": result])
		case "ping":
			return encodeResponse(["jsonrpc": "2.0", "id": id!, "result": [:]])
		case "tools/list":
			return encodeResponse(["jsonrpc": "2.0", "id": id!, "result": ["tools": Self.toolDefinitions]])
		case "tools/call":
			let name = params["name"] as? String ?? ""
			let arguments = params["arguments"] as? [String: Any] ?? [:]
			let result = await callTool(name: name, arguments: arguments)
			return encodeResponse(["jsonrpc": "2.0", "id": id!, "result": result])
		default:
			return encodeResponse(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": -32601, "message": "Method not found: \(method)"]])
		}
	}

	private func encodeResponse(_ object: [String: Any]) -> Data? {
		try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
	}

	private static var filterProperties: [String: Any] {
		[
			"date": ["type": "string", "description": "today, yesterday, or YYYY-MM-DD. Defaults to today."],
			"start": ["type": "string", "description": "ISO 8601 start timestamp. Requires end."],
			"end": ["type": "string", "description": "ISO 8601 end timestamp. Requires start."],
			"device": ["type": "string", "description": "Device id or name. Use list_devices for values. Comma-separated values are allowed."],
			"applications": ["type": "array", "items": ["type": "string"], "description": "Bundle identifiers or application names. Empty means all applications."],
			"websites": ["type": "array", "items": ["type": "string"], "description": "Domains or URLs. Empty means no website filter."],
			"include_synced": ["type": "boolean", "description": "Include synced devices. Defaults to true."],
		]
	}

	private static var toolDefinitions: [[String: Any]] {
		var getProperties = filterProperties
		getProperties["format"] = ["type": "string", "enum": ["json", "text"], "description": "Response format. Defaults to json."]
		var checkProperties = filterProperties
		checkProperties["threshold_minutes"] = ["type": "number", "description": "Threshold in minutes. Use threshold_seconds or threshold for other units."]
		checkProperties["threshold_seconds"] = ["type": "number", "description": "Threshold in seconds."]
		checkProperties["threshold"] = ["type": "string", "description": "Threshold text such as 90m, 2h, or 3600s."]
		return [
			[
				"name": "get_screen_time",
				"description": "Get Screen Time usage for a date range, with optional filters for device, application, and website. Returns totals, application usage, website usage, and per-device usage.",
				"inputSchema": ["type": "object", "properties": getProperties],
			],
			[
				"name": "check_screen_time",
				"description": "Check whether Screen Time today is strictly greater than a threshold, with optional filters for device, application, and website. Returns exceeded (boolean), total_seconds, threshold_seconds, certainty, and the full report.",
				"inputSchema": ["type": "object", "properties": checkProperties, "required": []],
			],
			[
				"name": "list_apps",
				"description": "List application usage for a date range, highest usage first.",
				"inputSchema": ["type": "object", "properties": filterProperties],
			],
			[
				"name": "list_websites",
				"description": "List website usage by domain for a date range, highest usage first.",
				"inputSchema": ["type": "object", "properties": filterProperties],
			],
			[
				"name": "list_devices",
				"description": "List devices that have Screen Time data, including this Mac and synced devices.",
				"inputSchema": ["type": "object", "properties": [:]],
			],
			[
				"name": "get_status",
				"description": "Report data source availability and readability.",
				"inputSchema": ["type": "object", "properties": [:]],
			],
		]
	}

	private func stringList(_ value: Any?) -> [String] {
		if let text = value as? String { return QueryBuilder.splitList(text) }
		if let list = value as? [Any] { return list.compactMap { $0 as? String }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
		return []
	}

	private func query(from arguments: [String: Any], threshold: Double? = nil) throws -> UsageQuery {
		let deviceList = stringList(arguments["device"] ?? arguments["devices"])
		let applications = stringList(arguments["applications"] ?? arguments["apps"])
		let websites = stringList(arguments["websites"])
		var includeSynced = true
		if let value = arguments["include_synced"] as? Bool { includeSynced = value }
		if let value = arguments["include_synced_devices"] as? Bool { includeSynced = value }
		return try QueryBuilder.makeQuery(
			date: arguments["date"] as? String,
			start: arguments["start"] as? String,
			end: arguments["end"] as? String,
			devices: deviceList,
			applications: applications,
			websites: websites,
			includeSynced: includeSynced,
			thresholdSeconds: threshold
		)
	}

	private func callTool(name: String, arguments: [String: Any]) async -> [String: Any] {
		do {
			switch name {
			case "get_screen_time":
				let report = try await provider.report(for: try query(from: arguments))
				if (arguments["format"] as? String)?.lowercased() == "text" {
					return ["content": [["type": "text", "text": TextFormat.summary(report)]], "isError": false]
				}
				return try encodeContent(report)
			case "check_screen_time":
				var threshold: Double?
				if let minutes = arguments["threshold_minutes"] as? Double { threshold = minutes * 60 }
				if let minutes = arguments["threshold_minutes"] as? Int { threshold = Double(minutes) * 60 }
				if let seconds = arguments["threshold_seconds"] as? Double { threshold = seconds }
				if let seconds = arguments["threshold_seconds"] as? Int { threshold = Double(seconds) }
				if let text = arguments["threshold"] as? String { threshold = TimeSupport.parseDurationText(text) }
				guard let threshold else {
					throw LibreScreenTimeError.invalidQuery("threshold_minutes, threshold_seconds, or threshold is required.")
				}
				let report = try await provider.report(for: try query(from: arguments, threshold: threshold))
				guard let evaluation = report.threshold else {
					throw LibreScreenTimeError.invalidQuery("The provider did not evaluate the threshold.")
				}
				let object: [String: Any] = [
					"exceeded": evaluation.exceeded,
					"threshold_seconds": evaluation.thresholdSeconds,
					"total_seconds": evaluation.totalSeconds,
					"delta_seconds": evaluation.deltaSeconds,
					"certainty": evaluation.certainty,
					"report": try JSONSerialization.jsonObject(with: JSONCoding.encode(report)),
				]
				let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
				return ["content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]], "structuredContent": object, "isError": false]
			case "list_apps":
				let report = try await provider.report(for: try query(from: arguments))
				return try encodeContent(report.applications)
			case "list_websites":
				let report = try await provider.report(for: try query(from: arguments))
				return try encodeContent(report.websites)
			case "list_devices":
				let devices = try await provider.devices()
				return try encodeContent(devices)
			case "get_status":
				let sources = await provider.status()
				return try encodeContent(StatusPayload(sources: sources, version: version))
			default:
				return ["content": [["type": "text", "text": "Unknown tool: \(name)"]], "isError": true]
			}
		} catch {
			return ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
		}
	}

	private func encodeContent<T: Encodable>(_ value: T) throws -> [String: Any] {
		let data = try JSONCoding.encode(value, pretty: true)
		let text = String(decoding: data, as: UTF8.self)
		let json = try JSONSerialization.jsonObject(with: data)
		if let object = json as? [String: Any] {
			return ["content": [["type": "text", "text": text]], "structuredContent": object, "isError": false]
		}
		return ["content": [["type": "text", "text": text]], "isError": false]
	}
}

private struct StatusPayload: Encodable {
	var sources: [SourceStatus]
	var version: String
}

public final class MCPStdioServer {
	private let handleMessage: @Sendable (Data) async -> Data?

	public init(handler: MCPHandler) {
		self.handleMessage = { await handler.handle($0) }
	}

	public init(handle: @escaping @Sendable (Data) async -> Data?) {
		self.handleMessage = handle
	}

	public func run() async {
		let input = FileHandle.standardInput
		let output = FileHandle.standardOutput
		var pendingLine: String?
		while true {
			let line: String
			if let pending = pendingLine {
				line = pending
				pendingLine = nil
			} else {
				guard let next = readLine(strippingNewline: true) else { break }
				line = next
			}
			if line.isEmpty { continue }
			if line.lowercased().hasPrefix("content-length:") {
				guard let length = Int(line.split(separator: ":", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? "") else { continue }
				while let header = readLine(strippingNewline: true), !header.isEmpty {}
				var body = Data()
				while body.count < length {
					guard let chunk = try? input.read(upToCount: length - body.count), !chunk.isEmpty else { break }
					body.append(chunk)
				}
				if let response = await handleMessage(body) {
					let header = Data("Content-Length: \(response.count)\r\n\r\n".utf8)
					try? output.write(contentsOf: header + response)
				}
				continue
			}
			guard let response = await handleMessage(Data(line.utf8)) else { continue }
			var out = response
			out.append(Data("\n".utf8))
			try? output.write(contentsOf: out)
		}
	}
}
