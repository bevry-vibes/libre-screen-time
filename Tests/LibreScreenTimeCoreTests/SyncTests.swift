import Foundation
import Network
import Testing
@testable import LibreScreenTimeCore

struct InProcessSyncTransport: SyncTransport {
	let handler: @Sendable (HTTPRequest) async -> HTTPResponse

	func send(_ request: HTTPRequest) async throws -> SyncHTTPResponse {
		let response = await handler(request)
		return SyncHTTPResponse(status: response.status, body: response.body, headers: response.headers)
	}
}

@Suite struct SyncTests {
	final class Clock: @unchecked Sendable {
		var now: Date
		init(_ now: Date) { self.now = now }
	}

	final class Counter: @unchecked Sendable {
		private let lock = NSLock()
		private var count = 0

		func increment() {
			lock.lock()
			count += 1
			lock.unlock()
		}

		var value: Int {
			lock.lock()
			defer { lock.unlock() }
			return count
		}
	}

	func makeService(clock: Clock) -> MacSyncService {
		let baseURL = FileManager.default.temporaryDirectory.appendingPathComponent("lst-sync-state-\(UUID().uuidString).json")
		let stateURL = baseURL
		let retentionURL = baseURL.appendingPathExtension("retention")
		let devices = [DeviceInfo(id: "mac-abc12345", name: "Test Mac", model: "Mac", platform: "macOS", isLocal: false)]
		let sample = UsageSample(kind: .application, identifier: "com.example.mac", name: "Mac App", deviceID: "mac-abc12345", deviceName: "Test Mac", start: TestSupport.date("2026-12-19T09:00:00Z"), end: TestSupport.date("2026-12-19T10:00:00Z"), source: "biome.screentime")
		let retentionStore = RetentionStore(url: retentionURL, now: { clock.now })
		return MacSyncService(stateURL: stateURL, retentionStore: retentionStore, snapshotProvider: { retention, macPublicKey in
			SyncSnapshotPayload(generatedAt: clock.now, macDeviceID: "mac-abc12345", macName: "Test Mac", snapshot: UsageSnapshotFile(generatedAt: clock.now, samples: [sample], devices: devices, sources: [], notes: ["retention=\(retention.rawValue) key=\(macPublicKey.prefix(6))"]))
		}, now: { clock.now })
	}

	@Test func pairingAndEncryptedPullRoundTrip() async throws {
		let clock = Clock(TestSupport.date("2026-12-19T10:00:00Z"))
		let service = makeService(clock: clock)
		let infoBefore = service.info()
		#expect(infoBefore.pairingAvailable == false)
		#expect(infoBefore.protocolVersion == SyncCrypto.protocolVersion)

		let codeInfo = service.startPairing()
		#expect(codeInfo.code.count == 6 && codeInfo.code.allSatisfy(\.isNumber))
		#expect(service.info().pairingAvailable)

		let iphone = SyncKeyPair.generate()
		let client = SyncHTTPClient(transport: InProcessSyncTransport { await service.respond(to: $0) })
		let paired = try await client.pair(code: codeInfo.code, iphoneIdentity: iphone, iphoneName: "Test iPhone", macName: "Test Mac")
		#expect(paired.macPublicKey == service.info().publicKey)
		#expect(service.info().pairingAvailable == false)
		#expect(service.phones().map(\.name) == ["Test iPhone"])

		let payload = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 3, now: clock.now)
		#expect(payload.macDeviceID == "mac-abc12345")
		#expect(payload.macName == "Test Mac")
		#expect(payload.snapshot.samples.count == 1)
		#expect(payload.retention?.policy == .unlimited)
		#expect(payload.snapshot.notes.first?.contains("retention=unlimited") == true)

		let threeWeeks = RetentionSetting(policy: .threeWeeks, updatedAt: clock.now.addingTimeInterval(1))
		let second = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 2, retention: threeWeeks, now: clock.now.addingTimeInterval(2))
		#expect(second.retention?.policy == .threeWeeks)
		#expect(second.snapshot.notes.first?.contains("retention=threeWeeks") == true)
		#expect(service.retentionStore.policy() == .threeWeeks)

		let stale = RetentionSetting(policy: .today, updatedAt: clock.now)
		let third = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, retention: stale, now: clock.now.addingTimeInterval(3))
		#expect(third.retention?.policy == .threeWeeks)
		#expect(third.snapshot.notes.first?.contains("retention=threeWeeks") == true)

		let threeMonths = RetentionSetting(policy: .threeMonths, updatedAt: clock.now.addingTimeInterval(10))
		let fourth = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, retention: threeMonths, now: clock.now.addingTimeInterval(11))
		#expect(fourth.retention?.policy == .threeMonths)
		#expect(fourth.snapshot.notes.first?.contains("retention=threeMonths") == true)

		service.removePhone(iphonePublicKey: iphone.publicKey)
		do {
			_ = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, now: clock.now)
			Issue.record("Expected unauthorized")
		} catch let error as SyncError {
			if case .httpStatus(let status, _) = error { #expect(status == 403) } else { Issue.record("Unexpected error: \(error)") }
		}
	}

	@Test func wrongPairingCodeConsumesCode() async throws {
		let clock = Clock(TestSupport.date("2026-12-19T10:00:00Z"))
		let service = makeService(clock: clock)
		let codeInfo = service.startPairing()
		let wrong = codeInfo.code == "000000" ? "111111" : "000000"
		let iphone = SyncKeyPair.generate()
		let client = SyncHTTPClient(transport: InProcessSyncTransport { await service.respond(to: $0) })
		do {
			_ = try await client.pair(code: wrong, iphoneIdentity: iphone, iphoneName: "Test iPhone", macName: "Test Mac")
			Issue.record("Expected invalid code")
		} catch let error as SyncError {
			if case .httpStatus(let status, let message) = error {
				#expect(status == 403)
				#expect(message.contains("pairing code"))
			} else {
				Issue.record("Unexpected error: \(error)")
			}
		}
		#expect(service.info().pairingAvailable == false)
		do {
			_ = try await client.pair(code: codeInfo.code, iphoneIdentity: iphone, iphoneName: "Test iPhone", macName: "Test Mac")
			Issue.record("Expected pairing unavailable")
		} catch {
			#expect(service.phones().isEmpty)
		}
	}

	@Test func expiredPairingCodeAndReplayAndTamperAreRejected() async throws {
		let clock = Clock(TestSupport.date("2026-12-19T10:00:00Z"))
		let service = makeService(clock: clock)
		let iphone = SyncKeyPair.generate()
		let client = SyncHTTPClient(transport: InProcessSyncTransport { await service.respond(to: $0) })

		let codeInfo = service.startPairing()
		clock.now = clock.now.addingTimeInterval(SyncCrypto.pairingCodeLifetime + 1)
		#expect(service.info().pairingAvailable == false)
		_ = try? await client.pair(code: codeInfo.code, iphoneIdentity: iphone, iphoneName: "Test iPhone", macName: "Test Mac")
		#expect(service.phones().isEmpty)

		clock.now = TestSupport.date("2026-12-19T10:00:00Z")
		let freshCode = service.startPairing().code
		let paired = try await client.pair(code: freshCode, iphoneIdentity: iphone, iphoneName: "Test iPhone", macName: "Test Mac")

		let requestID = UUID().uuidString
		_ = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, requestID: requestID, now: clock.now)
		do {
			_ = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, requestID: requestID, now: clock.now)
			Issue.record("Expected replay rejection")
		} catch let error as SyncError {
			if case .httpStatus(let status, _) = error { #expect(status == 409) } else { Issue.record("Unexpected error: \(error)") }
		}

		do {
			_ = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, now: clock.now.addingTimeInterval(1000))
			Issue.record("Expected stale timestamp rejection")
		} catch let error as SyncError {
			if case .httpStatus(let status, _) = error { #expect(status == 410) } else { Issue.record("Unexpected error: \(error)") }
		}

		let unpaired = SyncKeyPair.generate()
		do {
			_ = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: unpaired, days: 1, now: clock.now)
			Issue.record("Expected unauthorized")
		} catch let error as SyncError {
			if case .httpStatus(let status, _) = error { #expect(status == 403) } else { Issue.record("Unexpected error: \(error)") }
		}

		let key = try SyncCrypto.sharedKey(localIdentity: iphone, peerPublicKey: paired.macPublicKey)
		let plaintext = try JSONCoding.encode(SyncPullPlaintext(requestID: UUID().uuidString, timestamp: clock.now.timeIntervalSince1970, days: 1), pretty: false)
		let sealed = try SyncCrypto.seal(plaintext, key: key, aad: SyncCrypto.pullAAD(macPublicKey: paired.macPublicKey, iphonePublicKey: iphone.publicKey))
		var tampered = Data(base64Encoded: sealed.sealed)!
		tampered[tampered.count - 1] ^= 0xFF
		let tamperedRequest = SyncPullRequest(iphonePublicKey: iphone.publicKey, sealed: tampered.base64EncodedString())
		let response = await service.respond(to: HTTPRequest(method: "POST", path: "/v1/sync/pull", body: try JSONCoding.encode(tamperedRequest, pretty: false)))
		#expect(response.status == 400)
	}

	@Test func cryptoAuthAndSealRoundTrip() throws {
		let macCode = "123456"
		let iphone = SyncKeyPair.generate()
		let mac = SyncKeyPair.generate()
		let auth = SyncCrypto.pairAuth(code: macCode, role: "iphone", macPublicKey: mac.publicKey, iphonePublicKey: iphone.publicKey)
		#expect(SyncCrypto.verifyPairAuth(code: macCode, role: "iphone", macPublicKey: mac.publicKey, iphonePublicKey: iphone.publicKey, authBase64: auth))
		#expect(!SyncCrypto.verifyPairAuth(code: macCode, role: "mac", macPublicKey: mac.publicKey, iphonePublicKey: iphone.publicKey, authBase64: auth))
		#expect(!SyncCrypto.verifyPairAuth(code: "654321", role: "iphone", macPublicKey: mac.publicKey, iphonePublicKey: iphone.publicKey, authBase64: auth))

		let keyA = try SyncCrypto.sharedKey(localIdentity: iphone, peerPublicKey: mac.publicKey)
		let keyB = try SyncCrypto.sharedKey(localIdentity: mac, peerPublicKey: iphone.publicKey)
		let aad = Data("aad".utf8)
		let sealed = try SyncCrypto.seal(Data("hello screen time".utf8), key: keyA, aad: aad)
		let opened = try SyncCrypto.open(sealed, key: keyB, aad: aad)
		#expect(String(decoding: opened, as: UTF8.self) == "hello screen time")
		#expect(throws: SyncError.self) { _ = try SyncCrypto.open(sealed, key: keyB, aad: Data("other".utf8)) }
	}

	@Test func syncedMacStoreCombinesSnapshots() throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("lst-macsync-\(UUID().uuidString).json")
		defer { try? FileManager.default.removeItem(at: url) }
		let store = SyncedMacStore(url: url)
		let identity = store.identity()
		#expect(identity.publicKey.count > 20)
		let sample = UsageSample(kind: .application, identifier: "com.example.mac", name: "Mac App", deviceID: "mac-abc12345", deviceName: "Test Mac", start: TestSupport.date("2026-12-19T09:00:00Z"), end: TestSupport.date("2026-12-19T10:00:00Z"), source: "biome.screentime")
		let payload = SyncSnapshotPayload(generatedAt: TestSupport.date("2026-12-19T10:00:00Z"), macDeviceID: "mac-abc12345", macName: "Test Mac", snapshot: UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-19T10:00:00Z"), samples: [sample], devices: [DeviceInfo(id: "mac-abc12345", name: "Test Mac", model: "Mac", platform: "macOS", isLocal: false)]))
		let mac = PairedMac(macPublicKey: "macpub", name: "Test Mac")
		store.upsertPaired(mac)
		store.upsertSnapshot(SyncedMacSnapshot(macPublicKey: "macpub", macName: "Test Mac", syncedAt: TestSupport.date("2026-12-19T10:05:00Z"), payload: payload))
		#expect(store.pairedMacs().first?.lastSyncedAt == TestSupport.date("2026-12-19T10:05:00Z"))
		let combined = store.combinedSnapshot()
		#expect(combined?.samples.count == 1)
		#expect(combined?.devices.first?.id == "mac-abc12345")
		#expect(combined?.notes.first?.contains("Test Mac") == true)

		let reloaded = SyncedMacStore(url: url)
		#expect(reloaded.identity() == identity)
		#expect(reloaded.snapshots().count == 1)
		reloaded.removePaired(macPublicKey: "macpub")
		#expect(reloaded.pairedMacs().isEmpty)
		#expect(reloaded.combinedSnapshot() == nil)
	}

	@Test func syncedMacStoreFiltersAndPrunesRetention() throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("lst-macsync-retention-\(UUID().uuidString).json")
		defer { try? FileManager.default.removeItem(at: url) }
		let store = SyncedMacStore(url: url)
		let oldSample = UsageSample(kind: .application, identifier: "com.example.old", name: "Old App", deviceID: "mac-abc12345", deviceName: "Test Mac", start: TestSupport.date("2026-12-01T09:00:00Z"), end: TestSupport.date("2026-12-01T10:00:00Z"), source: "biome.screentime")
		let recentSample = UsageSample(kind: .application, identifier: "com.example.recent", name: "Recent App", deviceID: "mac-abc12345", deviceName: "Test Mac", start: TestSupport.date("2026-12-19T09:00:00Z"), end: TestSupport.date("2026-12-19T10:00:00Z"), source: "biome.screentime")
		let devices = [DeviceInfo(id: "mac-abc12345", name: "Test Mac", model: "Mac", platform: "macOS", isLocal: false)]
		let payload = SyncSnapshotPayload(generatedAt: TestSupport.date("2026-12-19T10:00:00Z"), macDeviceID: "mac-abc12345", macName: "Test Mac", snapshot: UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-19T10:00:00Z"), samples: [oldSample, recentSample], devices: devices))
		let mac = PairedMac(macPublicKey: "macpub", name: "Test Mac")
		store.upsertPaired(mac)
		store.upsertSnapshot(SyncedMacSnapshot(macPublicKey: "macpub", macName: "Test Mac", syncedAt: TestSupport.date("2026-12-19T10:05:00Z"), payload: payload))
		let now = TestSupport.date("2026-12-19T12:00:00Z")
		let combined = store.combinedSnapshot(policy: .oneWeek, now: now)
		#expect(combined?.samples.count == 1)
		#expect(combined?.samples.first?.identifier == "com.example.recent")
		let pruned = store.pruneSnapshots(policy: .oneWeek, now: now)
		#expect(pruned)
		#expect(store.snapshots().first?.payload.snapshot.samples.count == 1)
		#expect(!store.pruneSnapshots(policy: .unlimited, now: now))
	}

	@Test func pairingRequestHintNotifiesMacWithoutReturningCode() async throws {
		let clock = Clock(TestSupport.date("2026-12-19T10:00:00Z"))
		let service = makeService(clock: clock)
		let requests = Counter()
		service.setPairingRequestHandler { requests.increment() }
		let client = SyncHTTPClient(transport: InProcessSyncTransport { await service.respond(to: $0) })
		let info = try await client.requestPairing()
		#expect(info.protocolVersion == SyncCrypto.protocolVersion)
		#expect(info.pairingAvailable == false)
		#expect(requests.value == 1)
		_ = try await client.info()
		#expect(requests.value == 1)
		clock.now = clock.now.addingTimeInterval(2)
		_ = try await client.requestPairing()
		#expect(requests.value == 2)
	}

	@Test func pairedMacsAreRemovedFromDiscoveredList() {
		let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: 47130)!)
		let paired = [PairedMac(macPublicKey: "paired-key", name: "Paired Mac")]
		let discovered = [
			DiscoveredMac(id: "paired-key", name: "Paired Mac", endpoint: endpoint, info: SyncInfo(publicKey: "paired-key", pairingAvailable: false)),
			DiscoveredMac(id: "new-key", name: "New Mac", endpoint: endpoint, info: SyncInfo(publicKey: "new-key", pairingAvailable: false)),
		]
		let unpaired = SyncPairingFilter.unpaired(discovered: discovered, paired: paired)
		#expect(unpaired.map(\.id) == ["new-key"])
	}

	@Test func realHTTPServerWithNWConnectionTransport() async throws {
		let clock = Clock(TestSupport.date("2026-12-19T10:00:00Z"))
		let service = makeService(clock: clock)
		let port: UInt16 = 47392
		let server = HTTPServer(handler: { await service.respond(to: $0) }, host: "127.0.0.1", port: port)
		try server.start()
		defer { server.stop() }
		let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
		let transport = NWConnectionSyncTransport(endpoint: endpoint, timeout: 5)
		let client = SyncHTTPClient(transport: transport)
		var ready = false
		for _ in 0..<30 {
			if (try? await client.info()) != nil {
				ready = true
				break
			}
			try await Task.sleep(for: .milliseconds(100))
		}
		#expect(ready)
		let requests = Counter()
		service.setPairingRequestHandler { requests.increment() }
		let requested = try await client.requestPairing()
		#expect(requested.publicKey == service.info().publicKey)
		#expect(requests.value == 1)
		_ = try await client.info()
		#expect(requests.value == 1)
		let code = service.startPairing().code
		let iphone = SyncKeyPair.generate()
		let paired = try await client.pair(code: code, iphoneIdentity: iphone, iphoneName: "Test iPhone", macName: "Test Mac")
		let payload = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: iphone, days: 1, now: clock.now)
		#expect(payload.macName == "Test Mac")
		#expect(payload.snapshot.samples.count == 1)
	}
}
