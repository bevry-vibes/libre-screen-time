import Foundation

public struct APIClient: Sendable {
	public let baseURL: URL
	public let token: String?

	public init(baseURL: URL = URL(string: "http://127.0.0.1:\(LibreScreenTimeVersion.defaultHTTPPort)")!, token: String? = nil) {
		self.baseURL = baseURL
		self.token = token
	}

	private func makeRequest(method: String, path: String, queryItems: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval) throws -> URLRequest {
		guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
			throw LibreScreenTimeError.serverFailure("Invalid server URL: \(baseURL.absoluteString)")
		}
		components.path = path
		if !queryItems.isEmpty {
			components.queryItems = queryItems
		}
		guard let url = components.url else {
			throw LibreScreenTimeError.serverFailure("Invalid request URL for \(path).")
		}
		var request = URLRequest(url: url)
		request.httpMethod = method
		request.timeoutInterval = timeout
		if let body {
			request.httpBody = body
			request.setValue("application/json", forHTTPHeaderField: "Content-Type")
		}
		if let token, !token.isEmpty {
			request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
		}
		return request
	}

	private func send(_ request: URLRequest) async throws -> (status: Int, body: Data) {
		let (data, response) = try await URLSession.shared.data(for: request)
		let status = (response as? HTTPURLResponse)?.statusCode ?? 0
		return (status, data)
	}

	public func isAvailable() async -> Bool {
		guard let request = try? makeRequest(method: "GET", path: "/health", timeout: 1.5) else { return false }
		guard let result = try? await send(request) else { return false }
		return result.status == 200
	}

	public func fetchReport(path: String, queryItems: [URLQueryItem]) async throws -> UsageReport {
		let request = try makeRequest(method: "GET", path: path, queryItems: queryItems, timeout: 30)
		let result: (status: Int, body: Data)
		do {
			result = try await send(request)
		} catch {
			throw LibreScreenTimeError.serverFailure(error.localizedDescription)
		}
		guard result.status == 200 else {
			throw LibreScreenTimeError.serverFailure(Self.errorMessage(from: result.body, status: result.status))
		}
		return try JSONCoding.decoder().decode(UsageReport.self, from: result.body)
	}

	public func fetchJSON(path: String, queryItems: [URLQueryItem] = []) async throws -> Data {
		let request = try makeRequest(method: "GET", path: path, queryItems: queryItems, timeout: 15)
		let result: (status: Int, body: Data)
		do {
			result = try await send(request)
		} catch {
			throw LibreScreenTimeError.serverFailure(error.localizedDescription)
		}
		guard result.status == 200 else {
			throw LibreScreenTimeError.serverFailure(Self.errorMessage(from: result.body, status: result.status))
		}
		return result.body
	}

	public func mcp(_ body: Data) async -> Data? {
		guard let request = try? makeRequest(method: "POST", path: "/mcp", body: body, timeout: 60) else { return nil }
		guard let result = try? await send(request) else { return nil }
		if result.status == 202 || result.body.isEmpty { return nil }
		if result.status == 200 { return result.body }
		let message = Self.errorMessage(from: result.body, status: result.status)
		let error: [String: Any] = ["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32000, "message": message]]
		return try? JSONSerialization.data(withJSONObject: error)
	}

	public static func errorMessage(from body: Data, status: Int) -> String {
		if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any], let message = object["error"] as? String {
			return message
		}
		return "HTTP \(status)"
	}
}
