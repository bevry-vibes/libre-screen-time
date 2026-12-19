import Foundation

public struct HTTPRequest: Sendable {
	public var method: String
	public var path: String
	public var query: [String: String]
	public var headers: [String: String]
	public var body: Data

	public init(method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:], body: Data = Data()) {
		self.method = method
		self.path = path
		self.query = query
		self.headers = headers
		self.body = body
	}
}

public struct HTTPResponse: Sendable {
	public var status: Int
	public var reason: String
	public var headers: [String: String]
	public var body: Data

	public init(status: Int, reason: String, headers: [String: String] = [:], body: Data = Data()) {
		self.status = status
		self.reason = reason
		self.headers = headers
		self.body = body
	}

	public static func json<T: Encodable>(_ value: T, status: Int = 200) -> HTTPResponse {
		do {
			let data = try JSONCoding.encode(value, pretty: true)
			return HTTPResponse(status: status, reason: statusText(status), headers: ["Content-Type": "application/json; charset=utf-8"], body: data)
		} catch {
			return jsonError("Failed to encode response: \(error.localizedDescription)", status: 500)
		}
	}

	public static func jsonObject(_ object: [String: Any], status: Int = 200) -> HTTPResponse {
		do {
			let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
			return HTTPResponse(status: status, reason: statusText(status), headers: ["Content-Type": "application/json; charset=utf-8"], body: data)
		} catch {
			return jsonError("Failed to encode response.", status: 500)
		}
	}

	public static func jsonError(_ message: String, status: Int) -> HTTPResponse {
		jsonObject(["error": message], status: status)
	}

	public static func text(_ text: String, status: Int = 200, contentType: String = "text/plain; charset=utf-8") -> HTTPResponse {
		HTTPResponse(status: status, reason: statusText(status), headers: ["Content-Type": contentType], body: Data(text.utf8))
	}

	public func serialized() -> Data {
		var head = "HTTP/1.1 \(status) \(reason)\r\n"
		var allHeaders = headers
		allHeaders["Content-Length"] = String(body.count)
		allHeaders["Connection"] = "close"
		allHeaders["Server"] = "libre-screen-time"
		for (key, value) in allHeaders.sorted(by: { $0.key < $1.key }) {
			head += "\(key): \(value)\r\n"
		}
		head += "\r\n"
		var data = Data(head.utf8)
		data.append(body)
		return data
	}

	public static func statusText(_ status: Int) -> String {
		switch status {
		case 200: return "OK"
		case 202: return "Accepted"
		case 204: return "No Content"
		case 400: return "Bad Request"
		case 401: return "Unauthorized"
		case 404: return "Not Found"
		case 405: return "Method Not Allowed"
		case 413: return "Payload Too Large"
		case 500: return "Internal Server Error"
		default: return "Status"
		}
	}

	public static func parseRequestHead(_ head: Data) -> (method: String, target: String, headers: [String: String])? {
		guard let text = String(data: head, encoding: .utf8) else { return nil }
		let lines = text.components(separatedBy: "\r\n")
		guard let requestLine = lines.first else { return nil }
		let parts = requestLine.split(separator: " ").map(String.init)
		guard parts.count >= 2 else { return nil }
		var headers: [String: String] = [:]
		for line in lines.dropFirst() {
			guard let colon = line.firstIndex(of: ":") else { continue }
			let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
			let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
			headers[key] = value
		}
		return (parts[0].uppercased(), parts[1], headers)
	}

	public static func parseTarget(_ target: String) -> (path: String, query: [String: String]) {
		guard let question = target.firstIndex(of: "?") else {
			return (target.removingPercentEncoding ?? target, [:])
		}
		let path = String(target[..<question])
		let queryString = String(target[target.index(after: question)...])
		var query: [String: String] = [:]
		for pair in queryString.split(separator: "&") {
			if let equal = pair.firstIndex(of: "=") {
				let key = String(pair[..<equal]).removingPercentEncoding ?? String(pair[..<equal])
				let value = String(pair[pair.index(after: equal)...]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(pair[pair.index(after: equal)...])
				query[key] = value
			} else if !pair.isEmpty {
				query[String(pair)] = "true"
			}
		}
		return (path.removingPercentEncoding ?? path, query)
	}
}

public struct HTTPRouter: Sendable {
	public let provider: any UsageReporting
	public let token: String?
	public let version: String

	public init(provider: any UsageReporting, token: String? = nil, version: String = LibreScreenTimeVersion.string) {
		self.provider = provider
		self.token = token
		self.version = version
	}

	public func respond(to request: HTTPRequest) async -> HTTPResponse {
		if request.method == "OPTIONS" {
			return HTTPResponse(status: 204, reason: "No Content", headers: ["Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "Authorization, Content-Type", "Access-Control-Allow-Methods": "GET, POST, OPTIONS"])
		}
		if request.path == "/health" && request.method == "GET" {
			return .jsonObject(["status": "ok", "name": "libre-screen-time", "version": version, "time": TimeSupport.iso8601(Date())])
		}
		if let token, !token.isEmpty {
			let header = request.headers["authorization"] ?? ""
			let expected = "Bearer " + token
			if header != expected {
				return .jsonError("Unauthorized.", status: 401)
			}
		}
		do {
			switch (request.method, request.path) {
			case ("GET", "/v1/usage"), ("GET", "/v1/usage/today"):
				let query = try makeQuery(from: request.query)
				let report = try await provider.report(for: query)
				if request.query["format"]?.lowercased() == "text" {
					return .text(TextFormat.summary(report))
				}
				return .json(report)
			case ("GET", "/v1/apps"):
				let query = try makeQuery(from: request.query)
				let report = try await provider.report(for: query)
				if request.query["format"]?.lowercased() == "text" {
					let lines = report.applications.map { "\(TimeSupport.formatDuration($0.seconds))  \($0.name) (\($0.identifier))" }
					return .text(lines.isEmpty ? "No application usage." : lines.joined(separator: "\n"))
				}
				return .jsonObject(elementsResponse(rangeStart: report.rangeStart, rangeEnd: report.rangeEnd, generatedAt: report.generatedAt, key: "applications", values: report.applications))
			case ("GET", "/v1/websites"):
				let query = try makeQuery(from: request.query)
				let report = try await provider.report(for: query)
				if request.query["format"]?.lowercased() == "text" {
					let lines = report.websites.map { "\(TimeSupport.formatDuration($0.seconds))  \($0.identifier)" }
					return .text(lines.isEmpty ? "No website usage." : lines.joined(separator: "\n"))
				}
				return .jsonObject(elementsResponse(rangeStart: report.rangeStart, rangeEnd: report.rangeEnd, generatedAt: report.generatedAt, key: "websites", values: report.websites))
			case ("GET", "/v1/devices"):
				let devices = try await provider.devices()
				return .jsonObject(["devices": (try? JSONSerialization.jsonObject(with: JSONCoding.encode(devices))) ?? []])
			case ("GET", "/v1/status"):
				let sources = await provider.status()
				return .jsonObject(["sources": (try? JSONSerialization.jsonObject(with: JSONCoding.encode(sources))) ?? [], "version": version])
			case ("GET", "/v1/suggestions"):
				let suggestions = await provider.suggestions()
				return .json(suggestions)
			case ("GET", "/v1/check"):
				let query = try makeQuery(from: request.query, requireThreshold: true)
				let report = try await provider.report(for: query)
				return .json(report)
			case ("POST", "/v1/check"):
				let query = try makeCheckQuery(body: request.body)
				let report = try await provider.report(for: query)
				return .json(report)
			case ("POST", "/mcp"):
				let handler = MCPHandler(provider: provider, version: version)
				guard let response = await handler.handle(request.body) else {
					return HTTPResponse(status: 202, reason: "Accepted", body: Data())
				}
				return HTTPResponse(status: 200, reason: "OK", headers: ["Content-Type": "application/json; charset=utf-8"], body: response)
			default:
				return .jsonError("Not found: \(request.method) \(request.path)", status: 404)
			}
		} catch let error as LibreScreenTimeError {
			return .jsonError(error.localizedDescription, status: statusCode(for: error))
		} catch {
			return .jsonError(error.localizedDescription, status: 500)
		}
	}

	private func statusCode(for error: LibreScreenTimeError) -> Int {
		switch error {
		case .invalidQuery: return 400
		case .fullDiskAccessRequired, .deviceAccessUnavailable: return 403
		case .snapshotMissing, .noDataSources: return 503
		default: return 500
		}
	}

	private func elementsResponse<T: Encodable>(rangeStart: Date, rangeEnd: Date, generatedAt: Date, key: String, values: [T]) -> [String: Any] {
		var object: [String: Any] = [
			"generatedAt": TimeSupport.iso8601(generatedAt),
			"rangeStart": TimeSupport.iso8601(rangeStart),
			"rangeEnd": TimeSupport.iso8601(rangeEnd),
		]
		object[key] = (try? JSONSerialization.jsonObject(with: JSONCoding.encode(values))) ?? []
		return object
	}

	public func makeQuery(from params: [String: String], requireThreshold: Bool = false) throws -> UsageQuery {
		let devices = QueryBuilder.splitList(params["device"] ?? params["devices"])
		let applications = QueryBuilder.splitList(params["app"] ?? params["application"] ?? params["applications"])
		let websites = QueryBuilder.splitList(params["website"] ?? params["websites"])
		var includeSynced = true
		if let raw = params["synced"] ?? params["include_synced"] ?? params["include_synced_devices"] {
			includeSynced = !["false", "0", "no", "off"].contains(raw.lowercased())
		}
		let threshold = try QueryBuilder.parseThreshold(
			minutes: params["threshold_minutes"] ?? params["minutes"],
			hours: params["threshold_hours"] ?? params["hours"],
			seconds: params["threshold_seconds"] ?? params["seconds"],
			over: params["threshold"] ?? params["over"]
		)
		if requireThreshold && threshold == nil {
			throw LibreScreenTimeError.invalidQuery("A threshold is required. Use minutes, seconds, threshold, or over.")
		}
		return try QueryBuilder.makeQuery(
			date: params["date"],
			start: params["start"],
			end: params["end"],
			devices: devices,
			applications: applications,
			websites: websites,
			includeSynced: includeSynced,
			thresholdSeconds: threshold
		)
	}

	private func makeCheckQuery(body: Data) throws -> UsageQuery {
		guard !body.isEmpty else {
			throw LibreScreenTimeError.invalidQuery("A JSON body is required.")
		}
		guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
			throw LibreScreenTimeError.invalidQuery("The JSON body must be an object.")
		}
		func stringList(_ value: Any?) -> [String] {
			if let text = value as? String { return QueryBuilder.splitList(text) }
			if let list = value as? [Any] { return list.compactMap { $0 as? String }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
			return []
		}
		let devices = stringList(object["devices"] ?? object["device"])
		let applications = stringList(object["applications"] ?? object["application"] ?? object["apps"])
		let websites = stringList(object["websites"] ?? object["website"])
		var includeSynced = true
		if let value = object["include_synced"] as? Bool { includeSynced = value }
		if let value = object["include_synced_devices"] as? Bool { includeSynced = value }
		var threshold: Double?
		if let minutes = object["threshold_minutes"] as? Double { threshold = minutes * 60 }
		if let minutes = object["threshold_minutes"] as? Int { threshold = Double(minutes) * 60 }
		if let seconds = object["threshold_seconds"] as? Double { threshold = seconds }
		if let seconds = object["threshold_seconds"] as? Int { threshold = Double(seconds) }
		if let text = object["threshold"] as? String ?? object["over"] as? String { threshold = TimeSupport.parseDurationText(text) }
		if threshold == nil {
			throw LibreScreenTimeError.invalidQuery("threshold_seconds, threshold_minutes, or threshold is required.")
		}
		return try QueryBuilder.makeQuery(
			date: object["date"] as? String,
			start: object["start"] as? String,
			end: object["end"] as? String,
			devices: devices,
			applications: applications,
			websites: websites,
			includeSynced: includeSynced,
			thresholdSeconds: threshold
		)
	}
}
