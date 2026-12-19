import Foundation
import CryptoKit

public final class MacSyncService: @unchecked Sendable {
	public typealias SnapshotProvider = @Sendable (_ retention: RetentionPolicy, _ macPublicKey: String) throws -> SyncSnapshotPayload

	private struct PersistedState: Codable {
		var identity: SyncKeyPair
		var pairedPhones: [PairedPhone]
	}

	public let stateURL: URL
	public let retentionStore: RetentionStore
	private let snapshotProvider: SnapshotProvider
	private let now: @Sendable () -> Date
	private let lock = NSLock()
	private var identity: SyncKeyPair
	private var pairedPhones: [PairedPhone]
	private var pairingCode: String?
	private var pairingExpiresAt: Date?
	private var seenRequests: [String: Date] = [:]
	private var pairingRequestHandler: (@Sendable () -> Void)?
	private var retentionChangedHandler: (@Sendable () -> Void)?
	private var lastPairingRequestNotified: Date?

	public init(stateURL: URL = LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("sync-state.json"), retentionStore: RetentionStore = RetentionStore(), snapshotProvider: @escaping SnapshotProvider, now: @escaping @Sendable () -> Date = { Date() }) {
		self.stateURL = stateURL
		self.retentionStore = retentionStore
		self.snapshotProvider = snapshotProvider
		self.now = now
		if let data = try? Data(contentsOf: stateURL),
			let loaded = try? JSONCoding.decoder().decode(PersistedState.self, from: data) {
			self.identity = loaded.identity
			self.pairedPhones = loaded.pairedPhones
		} else {
			let generated = SyncKeyPair.generate()
			self.identity = generated
			self.pairedPhones = []
			try? Self.writeState(PersistedState(identity: generated, pairedPhones: []), to: stateURL)
		}
	}

	private static func writeState(_ state: PersistedState, to url: URL) throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		let data = try JSONCoding.encode(state)
		try data.write(to: url, options: [.atomic])
		try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
	}

	private func persistLocked() {
		try? Self.writeState(PersistedState(identity: identity, pairedPhones: pairedPhones), to: stateURL)
	}

	public func info() -> SyncInfo {
		lock.lock()
		defer { lock.unlock() }
		let active = activeCodeLocked() != nil
		return SyncInfo(protocolVersion: SyncCrypto.protocolVersion, publicKey: identity.publicKey, pairingAvailable: active)
	}

	private func activeCodeLocked() -> PairingCodeInfo? {
		guard let code = pairingCode, let expiresAt = pairingExpiresAt, expiresAt > now() else { return nil }
		return PairingCodeInfo(code: code, expiresAt: expiresAt)
	}

	public func activePairingCode() -> PairingCodeInfo? {
		lock.lock()
		defer { lock.unlock() }
		return activeCodeLocked()
	}

	public func startPairing() -> PairingCodeInfo {
		lock.lock()
		defer { lock.unlock() }
		let code = SyncCrypto.randomCode()
		let expiresAt = now().addingTimeInterval(SyncCrypto.pairingCodeLifetime)
		pairingCode = code
		pairingExpiresAt = expiresAt
		return PairingCodeInfo(code: code, expiresAt: expiresAt)
	}

	public func cancelPairing() {
		lock.lock()
		pairingCode = nil
		pairingExpiresAt = nil
		lock.unlock()
	}

	public func setPairingRequestHandler(_ handler: (@Sendable () -> Void)?) {
		lock.lock()
		pairingRequestHandler = handler
		lock.unlock()
	}

	public func setRetentionChangedHandler(_ handler: (@Sendable () -> Void)?) {
		lock.lock()
		retentionChangedHandler = handler
		lock.unlock()
	}

	private func notifyRetentionChanged() {
		lock.lock()
		let handler = retentionChangedHandler
		lock.unlock()
		handler?()
	}

	private func notifyPairingRequested() {
		lock.lock()
		let current = now()
		if let last = lastPairingRequestNotified, current.timeIntervalSince(last) < 1 {
			lock.unlock()
			return
		}
		lastPairingRequestNotified = current
		let handler = pairingRequestHandler
		lock.unlock()
		handler?()
	}

	public func phones() -> [PairedPhone] {
		lock.lock()
		defer { lock.unlock() }
		return pairedPhones
	}

	public func removePhone(iphonePublicKey: String) {
		lock.lock()
		pairedPhones.removeAll { $0.iphonePublicKey == iphonePublicKey }
		persistLocked()
		lock.unlock()
	}

	public func handlePair(_ request: SyncPairRequest) throws -> SyncPairResponse {
		lock.lock()
		defer { lock.unlock() }
		guard let code = pairingCode, let expiresAt = pairingExpiresAt, expiresAt > now() else {
			pairingCode = nil
			pairingExpiresAt = nil
			throw SyncError.pairingUnavailable
		}
		// A code is single-use. Consume it even when authentication fails to block online guessing.
		pairingCode = nil
		pairingExpiresAt = nil
		guard SyncCrypto.validatePublicKey(request.iphonePublicKey) else { throw SyncError.invalidKey }
		guard SyncCrypto.verifyPairAuth(code: code, role: "iphone", macPublicKey: identity.publicKey, iphonePublicKey: request.iphonePublicKey, authBase64: request.auth) else {
			throw SyncError.invalidCode
		}
		let name = request.iphoneName.trimmingCharacters(in: .whitespacesAndNewlines)
		let phone = PairedPhone(iphonePublicKey: request.iphonePublicKey, name: name.isEmpty ? "iPhone" : String(name.prefix(80)), pairedAt: now())
		pairedPhones.removeAll { $0.iphonePublicKey == request.iphonePublicKey }
		pairedPhones.append(phone)
		persistLocked()
		let auth = SyncCrypto.pairAuth(code: code, role: "mac", macPublicKey: identity.publicKey, iphonePublicKey: request.iphonePublicKey)
		return SyncPairResponse(macPublicKey: identity.publicKey, auth: auth)
	}

	public func handlePull(_ request: SyncPullRequest) throws -> SyncPullResponse {
		lock.lock()
		guard SyncCrypto.validatePublicKey(request.iphonePublicKey) else {
			lock.unlock()
			throw SyncError.invalidKey
		}
		guard pairedPhones.contains(where: { $0.iphonePublicKey == request.iphonePublicKey }) else {
			lock.unlock()
			throw SyncError.unauthorized
		}
		let currentIdentity = identity
		lock.unlock()

		let key = try SyncCrypto.sharedKey(localIdentity: currentIdentity, peerPublicKey: request.iphonePublicKey)
		let plaintextData = try SyncCrypto.open(SyncEncryptedPayload(sealed: request.sealed), key: key, aad: SyncCrypto.pullAAD(macPublicKey: currentIdentity.publicKey, iphonePublicKey: request.iphonePublicKey))
		guard let plaintext = try? JSONCoding.decoder().decode(SyncPullPlaintext.self, from: plaintextData) else {
			throw SyncError.invalidPayload
		}
		let current = now()
		guard abs(current.timeIntervalSince1970 - plaintext.timestamp) <= SyncCrypto.requestWindow else {
			throw SyncError.codeExpired
		}
		guard !plaintext.requestID.isEmpty else { throw SyncError.invalidRequest }

		lock.lock()
		seenRequests = seenRequests.filter { current.timeIntervalSince($0.value) < SyncCrypto.requestWindow * 2 }
		if seenRequests[plaintext.requestID] != nil {
			lock.unlock()
			throw SyncError.replay
		}
		seenRequests[plaintext.requestID] = current
		lock.unlock()

		let retentionResult: (setting: RetentionSetting, changed: Bool)
		if let remote = plaintext.retention {
			retentionResult = retentionStore.applySynced(remote)
		} else {
			retentionResult = (retentionStore.setting(), false)
		}
		if retentionResult.changed {
			notifyRetentionChanged()
		}
		var payload = try snapshotProvider(retentionResult.setting.policy, currentIdentity.publicKey)
		payload.retention = retentionResult.setting
		let payloadData = try JSONCoding.encode(payload, pretty: false)
		let sealed = try SyncCrypto.seal(payloadData, key: key, aad: SyncCrypto.pullResponseAAD(macPublicKey: currentIdentity.publicKey, iphonePublicKey: request.iphonePublicKey, requestID: plaintext.requestID))
		return SyncPullResponse(sealed: sealed.sealed)
	}

	public func respond(to request: HTTPRequest) async -> HTTPResponse {
		do {
			switch (request.method, request.path) {
			case ("GET", "/v1/sync/info"):
				if request.query["requestPairing"] == "1" {
					notifyPairingRequested()
				}
				return .json(info())
			case ("POST", "/v1/sync/pair"):
				let pairRequest = try JSONCoding.decoder().decode(SyncPairRequest.self, from: request.body)
				return .json(try handlePair(pairRequest))
			case ("POST", "/v1/sync/pull"):
				let pullRequest = try JSONCoding.decoder().decode(SyncPullRequest.self, from: request.body)
				return .json(try handlePull(pullRequest))
			default:
				return .jsonError("Not found: \(request.method) \(request.path)", status: 404)
			}
		} catch let error as SyncError {
			return .jsonError(error.localizedDescription, status: Self.httpStatus(for: error))
		} catch {
			return .jsonError("Invalid sync request.", status: 400)
		}
	}

	static func httpStatus(for error: SyncError) -> Int {
		switch error {
		case .invalidCode, .pairingUnavailable, .unauthorized: return 403
		case .codeExpired: return 410
		case .replay: return 409
		case .invalidKey, .invalidPayload, .decryptionFailed, .invalidRequest, .protocolMismatch: return 400
		case .httpStatus(let status, _): return status
		case .transport: return 502
		}
	}
}
