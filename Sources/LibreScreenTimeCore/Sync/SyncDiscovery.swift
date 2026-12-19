import Foundation
import Network

public final class DiscoveredMac: @unchecked Sendable, Identifiable {
	public let id: String
	public let name: String
	public let endpoint: NWEndpoint
	public let info: SyncInfo

	public init(id: String, name: String, endpoint: NWEndpoint, info: SyncInfo) {
		self.id = id
		self.name = name
		self.endpoint = endpoint
		self.info = info
	}
}

public enum SyncPairingFilter {
	public static func unpaired(discovered: [DiscoveredMac], paired: [PairedMac]) -> [DiscoveredMac] {
		let pairedKeys = Set(paired.map(\.macPublicKey))
		return discovered.filter { !pairedKeys.contains($0.info.publicKey) }
	}
}

public struct NWConnectionSyncTransport: SyncTransport {
	public let endpoint: NWEndpoint
	public let timeout: TimeInterval

	public init(endpoint: NWEndpoint, timeout: TimeInterval = 10) {
		self.endpoint = endpoint
		self.timeout = timeout
	}

	public func send(_ request: HTTPRequest) async throws -> SyncHTTPResponse {
		try await NWHTTPTransport.send(endpoint: endpoint, data: SyncWire.serialize(request), timeout: timeout)
	}
}

private final class NWRequestState: @unchecked Sendable {
	private let lock = NSLock()
	private var continuation: CheckedContinuation<SyncHTTPResponse, Error>?
	private var connection: NWConnection?
	private var buffer = Data()
	private var finished = false

	func start(endpoint: NWEndpoint, data: Data, timeout: TimeInterval, continuation: CheckedContinuation<SyncHTTPResponse, Error>) {
		let connection = NWConnection(to: endpoint, using: .tcp)
		lock.lock()
		self.continuation = continuation
		self.connection = connection
		lock.unlock()
		let queue = DispatchQueue(label: "lst.sync.request")
		connection.stateUpdateHandler = { [weak self] state in
			guard let self else { return }
			switch state {
			case .ready:
				connection.send(content: data, completion: .contentProcessed { error in
					if let error {
						self.finish(.failure(SyncError.transport(error.localizedDescription)))
						return
					}
					self.receive(connection: connection)
				})
			case .failed(let error):
				self.finish(.failure(SyncError.transport(error.localizedDescription)))
			case .waiting(let error):
				self.finish(.failure(SyncError.transport(error.localizedDescription)))
			case .cancelled:
				self.finish(.failure(CancellationError()))
			default:
				break
			}
		}
		connection.start(queue: queue)
		DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
			self?.finish(.failure(SyncError.transport("Request timed out.")))
		}
	}

	private func receive(connection: NWConnection) {
		connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
			guard let self else { return }
			self.lock.lock()
			if let data { self.buffer.append(data) }
			let accumulated = self.buffer
			self.lock.unlock()
			if let expected = SyncWire.expectedResponseLength(accumulated), accumulated.count >= expected {
				if let response = SyncWire.parseResponse(accumulated) {
					self.finish(.success(response))
				} else {
					self.finish(.failure(SyncError.transport("Malformed sync response.")))
				}
				return
			}
			if let error {
				self.finish(.failure(SyncError.transport(error.localizedDescription)))
				return
			}
			if isComplete {
				if let response = SyncWire.parseResponse(accumulated) {
					self.finish(.success(response))
				} else {
					self.finish(.failure(SyncError.transport("Empty sync response.")))
				}
				return
			}
			self.receive(connection: connection)
		}
	}

	func finish(_ result: Result<SyncHTTPResponse, Error>) {
		lock.lock()
		if finished {
			lock.unlock()
			return
		}
		finished = true
		let continuation = self.continuation
		self.continuation = nil
		let connection = self.connection
		self.connection = nil
		lock.unlock()
		connection?.cancel()
		continuation?.resume(with: result)
	}
}

enum NWHTTPTransport {
	static func send(endpoint: NWEndpoint, data: Data, timeout: TimeInterval) async throws -> SyncHTTPResponse {
		let state = NWRequestState()
		return try await withTaskCancellationHandler {
			try await withCheckedThrowingContinuation { continuation in
				state.start(endpoint: endpoint, data: data, timeout: timeout, continuation: continuation)
			}
		} onCancel: {
			state.finish(.failure(CancellationError()))
		}
	}
}

private final class EndpointCollector: @unchecked Sendable {
	private let lock = NSLock()
	private var items: [String: NWEndpoint] = [:]

	func add(name: String, endpoint: NWEndpoint) {
		lock.lock()
		items[name] = endpoint
		lock.unlock()
	}

	func list() -> [(String, NWEndpoint)] {
		lock.lock()
		defer { lock.unlock() }
		return items.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
	}
}

public final class BonjourSyncBrowser: @unchecked Sendable {
	public init() {}

	public func discover(timeout: TimeInterval = 3) async -> [DiscoveredMac] {
		let endpoints = await browse(timeout: timeout)
		var results: [DiscoveredMac] = []
		await withTaskGroup(of: DiscoveredMac?.self) { group in
			for (name, endpoint) in endpoints {
				group.addTask {
					let client = SyncHTTPClient(transport: NWConnectionSyncTransport(endpoint: endpoint, timeout: 3))
					guard let info = try? await client.info() else { return nil }
					return DiscoveredMac(id: info.publicKey, name: name, endpoint: endpoint, info: info)
				}
			}
			for await item in group {
				if let item { results.append(item) }
			}
		}
		return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	private func browse(timeout: TimeInterval) async -> [(String, NWEndpoint)] {
		let collector = EndpointCollector()
		let parameters = NWParameters.tcp
		parameters.includePeerToPeer = true
		let browser = NWBrowser(for: .bonjour(type: SyncCrypto.serviceType, domain: nil), using: parameters)
		browser.browseResultsChangedHandler = { results, _ in
			for result in results {
				if case .service(let name, _, _, _) = result.endpoint {
					collector.add(name: name, endpoint: result.endpoint)
				}
			}
		}
		let queue = DispatchQueue(label: "lst.sync.bonjour")
		browser.start(queue: queue)
		try? await Task.sleep(for: .seconds(timeout))
		browser.cancel()
		return collector.list()
	}
}
