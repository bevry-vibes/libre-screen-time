import Foundation
import Network

public final class HTTPServer: @unchecked Sendable {
	private let respondHandler: @Sendable (HTTPRequest) async -> HTTPResponse
	public let host: String
	public let port: UInt16
	public let bonjourServiceName: String?
	public let bonjourServiceType: String
	private let queue = DispatchQueue(label: "libre-screen-time.http-server")
	private var listener: NWListener?

	public convenience init(router: HTTPRouter, host: String = "127.0.0.1", port: UInt16 = UInt16(LibreScreenTimeVersion.defaultHTTPPort)) {
		self.init(handler: { await router.respond(to: $0) }, host: host, port: port)
	}

	public init(handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse, host: String = "127.0.0.1", port: UInt16 = UInt16(LibreScreenTimeVersion.defaultHTTPPort), bonjourServiceName: String? = nil, bonjourServiceType: String = SyncCrypto.serviceType) {
		self.respondHandler = handler
		self.host = host
		self.port = port
		self.bonjourServiceName = bonjourServiceName
		self.bonjourServiceType = bonjourServiceType
	}

	public func start() throws {
		let parameters = NWParameters.tcp
		parameters.allowLocalEndpointReuse = true
		guard let nwPort = NWEndpoint.Port(rawValue: port) else {
			throw LibreScreenTimeError.serverFailure("Invalid port: \(port)")
		}
		let bindHost = host != "0.0.0.0" && host != "any" && host != "::"
		if bindHost {
			parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: nwPort)
		}
		let listener: NWListener
		do {
			if bindHost {
				listener = try NWListener(using: parameters)
			} else {
				listener = try NWListener(using: parameters, on: nwPort)
			}
		} catch {
			throw LibreScreenTimeError.serverFailure(error.localizedDescription)
		}
		if let bonjourServiceName {
			listener.service = NWListener.Service(name: bonjourServiceName, type: bonjourServiceType)
		}
		listener.newConnectionHandler = { [weak self] connection in
			self?.handle(connection)
		}
		listener.stateUpdateHandler = { state in
			if case .failed(let error) = state {
				FileHandle.standardError.write(Data("libre-screen-time server failed: \(error.localizedDescription)\n".utf8))
			}
		}
		listener.start(queue: queue)
		self.listener = listener
	}

	public func stop() {
		listener?.cancel()
		listener = nil
	}

	public func wait() async {
		while true {
			try? await Task.sleep(for: .seconds(3600))
		}
	}

	private func handle(_ connection: NWConnection) {
		connection.start(queue: queue)
		receive(connection, buffer: Data())
	}

	private func receive(_ connection: NWConnection, buffer: Data) {
		connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
			guard let self else { connection.cancel(); return }
			var accumulated = buffer
			if let data { accumulated.append(data) }
			if let error {
				connection.cancel()
				_ = error
				return
			}
			let headerSeparator = Data("\r\n\r\n".utf8)
			if let range = accumulated.range(of: headerSeparator) {
				let head = accumulated.subdata(in: accumulated.startIndex..<range.lowerBound)
				guard let parsed = HTTPResponse.parseRequestHead(head) else {
					connection.send(content: HTTPResponse.jsonError("Malformed request.", status: 400).serialized(), completion: .contentProcessed { _ in connection.cancel() })
					return
				}
				let contentLength = Int(parsed.headers["content-length"] ?? "0") ?? 0
				let bodyStart = range.upperBound
				let available = accumulated.count - (bodyStart - accumulated.startIndex)
				if contentLength > 10_000_000 {
					connection.send(content: HTTPResponse.jsonError("Request body is too large.", status: 413).serialized(), completion: .contentProcessed { _ in connection.cancel() })
					return
				}
				if available >= contentLength {
					let body = accumulated.subdata(in: bodyStart..<(bodyStart + contentLength))
					let (path, query) = HTTPResponse.parseTarget(parsed.target)
					let request = HTTPRequest(method: parsed.method, path: path, query: query, headers: parsed.headers, body: body)
					Task {
						let response = await self.respondHandler(request)
						connection.send(content: response.serialized(), completion: .contentProcessed { _ in connection.cancel() })
					}
					return
				}
				self.receive(connection, buffer: accumulated)
				return
			}
			if isComplete {
				connection.cancel()
				return
			}
			self.receive(connection, buffer: accumulated)
		}
	}
}
