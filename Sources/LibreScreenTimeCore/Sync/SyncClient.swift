import Foundation

public struct SyncHTTPResponse: Sendable {
	public var status: Int
	public var body: Data
	public var headers: [String: String]

	public init(status: Int, body: Data, headers: [String: String] = [:]) {
		self.status = status
		self.body = body
		self.headers = headers
	}
}

public protocol SyncTransport: Sendable {
	func send(_ request: HTTPRequest) async throws -> SyncHTTPResponse
}

public struct URLSessionSyncTransport: SyncTransport {
	public let baseURL: URL
	public let timeout: TimeInterval

	public init(baseURL: URL, timeout: TimeInterval = 10) {
		self.baseURL = baseURL
		self.timeout = timeout
	}

	public func send(_ request: HTTPRequest) async throws -> SyncHTTPResponse {
		guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
			throw SyncError.transport("Invalid address.")
		}
		components.path = request.path
		if !request.query.isEmpty {
			components.queryItems = request.query.map { URLQueryItem(name: $0.key, value: $0.value) }
		}
		guard let url = components.url else { throw SyncError.transport("Invalid address.") }
		var urlRequest = URLRequest(url: url)
		urlRequest.httpMethod = request.method
		urlRequest.timeoutInterval = timeout
		if !request.body.isEmpty {
			urlRequest.httpBody = request.body
			urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
		}
		for (key, value) in request.headers {
			urlRequest.setValue(value, forHTTPHeaderField: key)
		}
		do {
			let (data, response) = try await URLSession.shared.data(for: urlRequest)
			let http = response as? HTTPURLResponse
			let headers = Dictionary(uniqueKeysWithValues: (http?.allHeaderFields ?? [:]).compactMap { key, value -> (String, String)? in
				guard let key = key as? String else { return nil }
				return (key.lowercased(), String(describing: value))
			})
			return SyncHTTPResponse(status: http?.statusCode ?? 0, body: data, headers: headers)
		} catch {
			throw SyncError.transport(error.localizedDescription)
		}
	}
}

public struct SyncHTTPClient: Sendable {
	public let transport: any SyncTransport

	public init(transport: any SyncTransport) {
		self.transport = transport
	}

	private func send(_ request: HTTPRequest) async throws -> SyncHTTPResponse {
		let response = try await transport.send(request)
		guard (200..<300).contains(response.status) else {
			let message = APIClient.errorMessage(from: response.body, status: response.status)
			throw SyncError.httpStatus(response.status, message)
		}
		return response
	}

	public func info(requestPairing: Bool = false) async throws -> SyncInfo {
		var query: [String: String] = [:]
		if requestPairing {
			query["requestPairing"] = "1"
		}
		let response = try await send(HTTPRequest(method: "GET", path: "/v1/sync/info", query: query))
		guard let info = try? JSONCoding.decoder().decode(SyncInfo.self, from: response.body) else {
			throw SyncError.invalidPayload
		}
		guard info.protocolVersion == SyncCrypto.protocolVersion else {
			throw SyncError.protocolMismatch
		}
		return info
	}

	public func requestPairing() async throws -> SyncInfo {
		try await info(requestPairing: true)
	}

	public func pair(code: String, iphoneIdentity: SyncKeyPair, iphoneName: String, macName: String, manualAddress: String? = nil) async throws -> PairedMac {
		let info = try await info()
		let auth = SyncCrypto.pairAuth(code: code, role: "iphone", macPublicKey: info.publicKey, iphonePublicKey: iphoneIdentity.publicKey)
		let pairRequest = SyncPairRequest(iphonePublicKey: iphoneIdentity.publicKey, iphoneName: iphoneName, auth: auth)
		let response = try await send(HTTPRequest(method: "POST", path: "/v1/sync/pair", body: try JSONCoding.encode(pairRequest, pretty: false)))
		guard let pairResponse = try? JSONCoding.decoder().decode(SyncPairResponse.self, from: response.body) else {
			throw SyncError.invalidPayload
		}
		guard pairResponse.macPublicKey == info.publicKey else {
			throw SyncError.invalidPayload
		}
		guard SyncCrypto.verifyPairAuth(code: code, role: "mac", macPublicKey: pairResponse.macPublicKey, iphonePublicKey: iphoneIdentity.publicKey, authBase64: pairResponse.auth) else {
			throw SyncError.decryptionFailed
		}
		_ = try SyncCrypto.sharedKey(localIdentity: iphoneIdentity, peerPublicKey: pairResponse.macPublicKey)
		return PairedMac(macPublicKey: pairResponse.macPublicKey, name: macName, pairedAt: Date(), manualAddress: manualAddress, lastSyncedAt: nil)
	}

	public func pull(macPublicKey: String, iphoneIdentity: SyncKeyPair, days: Int = 7, retention: RetentionSetting? = nil, requestID: String = UUID().uuidString, now: Date = Date()) async throws -> SyncSnapshotPayload {
		let key = try SyncCrypto.sharedKey(localIdentity: iphoneIdentity, peerPublicKey: macPublicKey)
		let plaintext = SyncPullPlaintext(requestID: requestID, timestamp: now.timeIntervalSince1970, days: max(1, min(days, SyncCrypto.maxDays)), retention: retention)
		let plaintextData = try JSONCoding.encode(plaintext, pretty: false)
		let sealed = try SyncCrypto.seal(plaintextData, key: key, aad: SyncCrypto.pullAAD(macPublicKey: macPublicKey, iphonePublicKey: iphoneIdentity.publicKey))
		let pullRequest = SyncPullRequest(iphonePublicKey: iphoneIdentity.publicKey, sealed: sealed.sealed)
		let response = try await send(HTTPRequest(method: "POST", path: "/v1/sync/pull", body: try JSONCoding.encode(pullRequest, pretty: false)))
		guard let pullResponse = try? JSONCoding.decoder().decode(SyncPullResponse.self, from: response.body) else {
			throw SyncError.invalidPayload
		}
		let opened = try SyncCrypto.open(SyncEncryptedPayload(sealed: pullResponse.sealed), key: key, aad: SyncCrypto.pullResponseAAD(macPublicKey: macPublicKey, iphonePublicKey: iphoneIdentity.publicKey, requestID: plaintext.requestID))
		guard let payload = try? JSONCoding.decoder().decode(SyncSnapshotPayload.self, from: opened) else {
			throw SyncError.invalidPayload
		}
		guard payload.protocolVersion == SyncCrypto.protocolVersion else {
			throw SyncError.protocolMismatch
		}
		return payload
	}
}

public enum SyncWire {
	public static func serialize(_ request: HTTPRequest) -> Data {
		var target = request.path
		if !request.query.isEmpty {
			let query = request.query.keys.sorted().map { key in
				"\(escape(key))=\(escape(request.query[key] ?? ""))"
			}.joined(separator: "&")
			target += "?" + query
		}
		var head = "\(request.method) \(target) HTTP/1.1\r\nHost: libre-screen-time\r\nConnection: close\r\nContent-Length: \(request.body.count)\r\n"
		if !request.body.isEmpty {
			head += "Content-Type: application/json\r\n"
		}
		for (key, value) in request.headers {
			head += "\(key): \(value)\r\n"
		}
		head += "\r\n"
		var data = Data(head.utf8)
		data.append(request.body)
		return data
	}

	public static func parseResponse(_ data: Data) -> SyncHTTPResponse? {
		let separator = Data("\r\n\r\n".utf8)
		guard let range = data.range(of: separator) else { return nil }
		let headData = data.subdata(in: data.startIndex..<range.lowerBound)
		let bodyData = data.subdata(in: range.upperBound..<data.endIndex)
		guard let head = String(data: headData, encoding: .utf8) else { return nil }
		let lines = head.components(separatedBy: "\r\n")
		guard let statusLine = lines.first else { return nil }
		let parts = statusLine.split(separator: " ")
		guard parts.count >= 2, let status = Int(parts[1]) else { return nil }
		var headers: [String: String] = [:]
		for line in lines.dropFirst() {
			guard let colon = line.firstIndex(of: ":") else { continue }
			headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
		}
		return SyncHTTPResponse(status: status, body: bodyData, headers: headers)
	}

	public static func expectedResponseLength(_ data: Data) -> Int? {
		let separator = Data("\r\n\r\n".utf8)
		guard let range = data.range(of: separator) else { return nil }
		let headData = data.subdata(in: data.startIndex..<range.lowerBound)
		guard let head = String(data: headData, encoding: .utf8) else { return nil }
		var contentLength = 0
		for line in head.components(separatedBy: "\r\n").dropFirst() {
			let parts = line.split(separator: ":", maxSplits: 1)
			if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
				contentLength = Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
			}
		}
		return range.upperBound + contentLength
	}

	static func escape(_ value: String) -> String {
		var allowed = CharacterSet.urlQueryAllowed
		allowed.remove(charactersIn: "&=+?")
		return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
	}
}
