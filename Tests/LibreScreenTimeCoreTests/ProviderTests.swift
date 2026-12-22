import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct ProviderTests {
	@Test func knowledgeCReadsAppAndWebsiteUsageAndDevice() throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ost-kc-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let dbURL = home.appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db")
		let base = TimeSupport.coreData(TestSupport.date("2026-12-19T09:00:00Z"))
		let statements = [
			"CREATE TABLE ZOBJECT (Z_PK INTEGER PRIMARY KEY, ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZENDDATE REAL, ZSTRUCTUREDMETADATA INTEGER, ZSOURCE INTEGER)",
			"CREATE TABLE ZSOURCE (Z_PK INTEGER PRIMARY KEY, ZBUNDLEID TEXT, ZDEVICEID TEXT)",
			"CREATE TABLE ZSTRUCTUREDMETADATA (Z_PK INTEGER PRIMARY KEY, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN TEXT)",
			"INSERT INTO ZSOURCE (Z_PK, ZBUNDLEID, ZDEVICEID) VALUES (1, 'com.apple.Safari', NULL)",
			"INSERT INTO ZSOURCE (Z_PK, ZBUNDLEID, ZDEVICEID) VALUES (2, 'com.apple.mobilemail', 'phone-uuid')",
			"INSERT INTO ZSTRUCTUREDMETADATA (Z_PK, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN) VALUES (1, 'github.com')",
			"INSERT INTO ZSTRUCTUREDMETADATA (Z_PK, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN) VALUES (2, 'www.kagi.com')",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (1, '/app/usage', 'com.example.local', \(base), \(base + 600), 1, 1)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (2, '/app/usage', 'com.apple.mobilemail', \(base), \(base + 300), 1, 2)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (3, '/app/webUsage', 'com.apple.Safari', \(base), \(base + 90), 1, 1)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (4, '/app/webUsage', 'com.apple.Safari', \(base + 100), \(base + 160), 2, 1)",
		]
		try SQLiteFixture.createKnowledgeDatabase(at: dbURL, statements: statements)
		let provider = KnowledgeCProvider(home: home)
		let interval = DateInterval(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"))
		let apps = try provider.appSamples(in: interval)
		#expect(apps.count == 2)
		#expect(apps.first { $0.identifier == "com.example.local" }?.deviceID == DeviceInfo.localID)
		#expect(apps.first { $0.identifier == "com.apple.mobilemail" }?.deviceID == "phone-uuid")
		let web = try provider.webSamples(in: interval)
		#expect(web.count == 2)
		#expect(web.map(\.identifier).sorted() == ["github.com", "kagi.com"])
		#expect(web.allSatisfy { $0.browserID == "com.apple.Safari" })
		let domains = try provider.domainSuggestions(in: interval)
		#expect(domains.contains("kagi.com"))
	}

	@Test func biomeAndMacServiceReadLocalAndSyncedDevices() async throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ost-biome-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let fm = FileManager.default
		let localDir = home.appendingPathComponent("Library/Biome/streams/restricted/ScreenTime.AppUsage/local")
		let remoteDir = home.appendingPathComponent("Library/Biome/streams/restricted/App.InFocus/remote/phone-uuid")
		try fm.createDirectory(at: localDir, withIntermediateDirectories: true)
		try fm.createDirectory(at: remoteDir, withIntermediateDirectories: true)
		let dayStart = TestSupport.date("2026-12-19T00:00:00Z").timeIntervalSince1970
		func appEvent(starting: Bool, seconds: Double, bundle: String) -> Data {
			ProtobufEncoder.fieldVarint(1, starting ? 1 : 0)
				.appendingProtobuf(ProtobufEncoder.fieldDouble(2, seconds))
				.appendingProtobuf(ProtobufEncoder.fieldString(3, bundle))
				.appendingProtobuf(ProtobufEncoder.fieldVarint(5, 1))
		}
		let localData = SEGBBuilder.build(entries: [
			.init(payload: appEvent(starting: true, seconds: dayStart + 3600, bundle: "com.example.mac"), state: 1, stamp: 0),
			.init(payload: appEvent(starting: false, seconds: dayStart + 4200, bundle: "com.example.mac"), state: 1, stamp: 0),
			.init(payload: appEvent(starting: true, seconds: dayStart + 5000, bundle: "com.example.deleted"), state: 3, stamp: 0),
		], creation: Date(timeIntervalSinceReferenceDate: 800_000_000))
		try localData.write(to: localDir.appendingPathComponent("800000000000000"))

		let coreStart = TimeSupport.coreData(TestSupport.date("2026-12-19T08:00:00Z"))
		func focusEvent(starting: Bool, seconds: Double, bundle: String) -> Data {
			ProtobufEncoder.fieldVarint(2, 1)
				.appendingProtobuf(ProtobufEncoder.fieldVarint(3, starting ? 1 : 0))
				.appendingProtobuf(ProtobufEncoder.fieldDouble(4, seconds))
				.appendingProtobuf(ProtobufEncoder.fieldString(6, bundle))
		}
		let remoteData = SEGBBuilder.build(entries: [
			.init(payload: focusEvent(starting: true, seconds: coreStart, bundle: "com.apple.mobilesafari"), state: 1, stamp: 0),
			.init(payload: focusEvent(starting: false, seconds: coreStart + 1800, bundle: "com.apple.mobilesafari"), state: 1, stamp: 0),
		], creation: Date(timeIntervalSinceReferenceDate: 800_000_000))
		try remoteData.write(to: remoteDir.appendingPathComponent("800000000000000"))

		let query = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"))
		let service = MacUsageService(home: home, now: { TestSupport.date("2026-12-19T12:00:00Z") })
		let report = try await service.report(for: query)
		#expect(abs(report.totalSeconds - 2400) < 0.001)
		#expect(report.applications.count == 2)
		#expect(report.devices.count == 2)
		let localOnly = try await service.report(for: UsageQuery(start: query.start, end: query.end, includeSyncedDevices: false))
		#expect(abs(localOnly.totalSeconds - 600) < 0.001)
		let phone = try await service.report(for: UsageQuery(start: query.start, end: query.end, deviceIDs: ["phone-uuid"]))
		#expect(abs(phone.totalSeconds - 1800) < 0.001)
		#expect(phone.applications.first?.name == "Safari")
		let devices = try await service.devices()
		#expect(devices.count == 2)
		#expect(devices.contains { $0.id == "phone-uuid" && !$0.isLocal })
		let snapshot = try service.makeSnapshot(in: DateInterval(start: query.start, end: query.end))
		#expect(!snapshot.samples.isEmpty)
	}

	@Test func appNameCatalogCoversAustralianApps() {
		#expect(AppNameCatalog.australianTopApps.count >= 200)
		#expect(AppNameCatalog.australianTopApps["com.amazon.aiv.AIVApp"] == "Amazon Prime Video")
		#expect(AppNameCatalog.australianTopApps["au.net.abc.ABCiView"] == "ABC iview")
		#expect(AppNameCatalog.australianTopApps["net.whatsapp.WhatsApp"] == "WhatsApp")
		#expect(AppNameCatalog.builtInName(for: "com.kongweiguang.gmark") == "Gmark")
		#expect(AppNameCatalog.builtInName(for: "app.moeka.moeka") == "Moeka")
		#expect(AppNameCatalog.builtInName(for: "app.suzuri.Suzuri") == "Suzuri")
		#expect(AppNameCatalog.builtInName(for: "dev.markion.app") == "Markion")
		#expect(AppNameCatalog.builtInName(for: "com.1password.1password") == "1Password")
		#expect(AppNameCatalog.builtInName(for: "com.apple.DeskCam") == "Desk View")
		#expect(AppNameCatalog.builtInName(for: "me.charlick.prismbooks") == "Prologue")
		#expect(AppNameCatalog.builtInName(for: "com.apple.shortcuts.droplet.3F4D66D2-62FF-4E72-B809-AA153A4A0B16") == "Shortcut Droplet")
	}

	@Test func biomeDevicePlatformsAndFallbackNames() async throws {
		#expect(BiomeProvider.platformName(1) == "iPadOS")
		#expect(BiomeProvider.platformName(2) == "iOS")
		#expect(BiomeProvider.platformName(3) == "macOS")
		#expect(BiomeProvider.platformName(4) == "macOS")
		#expect(BiomeProvider.platformName(5) == "tvOS")
		#expect(BiomeProvider.platformName(6) == "watchOS")
		#expect(BiomeProvider.platformName(7) == "HomePod")
		#expect(BiomeProvider.platformName(8) == "visionOS")
		#expect(BiomeProvider.platformName(999) == "Device")
		#expect(BiomeProvider.fallbackDeviceName(platform: 2, identifier: "96C9457C-A59E-4A8E-8773-E5EAFEBD1A6F") == "Synced iPhone 96C9457C")
		#expect(BiomeProvider.fallbackDeviceName(platform: 5, identifier: "BB66DDD8-4A08-4B98-A894-81173E63161C") == "Synced Apple TV BB66DDD8")

		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ost-biome-devices-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let syncURL = home.appendingPathComponent("Library/Biome/sync/sync.db")
		try SQLiteFixture.createKnowledgeDatabase(at: syncURL, statements: [
			"CREATE TABLE DevicePeer (device_identifier TEXT NOT NULL, name TEXT, model TEXT, platform INTEGER)",
			"INSERT INTO DevicePeer VALUES ('96C9457C-A59E-4A8E-8773-E5EAFEBD1A6F', '', '24C69', 2)",
			"INSERT INTO DevicePeer VALUES ('BB66DDD8-4A08-4B98-A894-81173E63161C', '', '23L781', 5)",
			"INSERT INTO DevicePeer VALUES ('11111111-1111-1111-1111-111111111111', 'Ben iPad', '24C69', 1)",
		])
		let remoteRoot = home.appendingPathComponent("Library/Biome/streams/restricted/App.InFocus/remote")
		let data = SEGBBuilder.build(entries: [.init(payload: Data([1, 2, 3]), state: 1, stamp: 0)], creation: Date(timeIntervalSinceReferenceDate: 800_000_000))
		for id in ["96C9457C-A59E-4A8E-8773-E5EAFEBD1A6F", "BB66DDD8-4A08-4B98-A894-81173E63161C", "11111111-1111-1111-1111-111111111111"] {
			let directory = remoteRoot.appendingPathComponent(id, isDirectory: true)
			try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
			try data.write(to: directory.appendingPathComponent("800000000000000"))
		}
		let devices = try BiomeProvider(home: home).deviceDirectory(now: TestSupport.date("2026-12-19T12:00:00Z"))
		#expect(devices.count == 4)
		#expect(devices.first { $0.id == "96C9457C-A59E-4A8E-8773-E5EAFEBD1A6F" }?.name == "Synced iPhone 96C9457C")
		#expect(devices.first { $0.id == "96C9457C-A59E-4A8E-8773-E5EAFEBD1A6F" }?.platform == "iOS")
		#expect(devices.first { $0.id == "BB66DDD8-4A08-4B98-A894-81173E63161C" }?.name == "Synced Apple TV BB66DDD8")
		#expect(devices.first { $0.id == "BB66DDD8-4A08-4B98-A894-81173E63161C" }?.platform == "tvOS")
		#expect(devices.first { $0.id == "11111111-1111-1111-1111-111111111111" }?.name == "Ben iPad")
		#expect(devices.first { $0.id == "11111111-1111-1111-1111-111111111111" }?.platform == "iPadOS")

		let knowledgeURL = home.appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db")
		try SQLiteFixture.createKnowledgeDatabase(at: knowledgeURL, statements: [
			"CREATE TABLE ZOBJECT (Z_PK INTEGER PRIMARY KEY, ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZENDDATE REAL, ZSTRUCTUREDMETADATA INTEGER, ZSOURCE INTEGER)",
			"CREATE TABLE ZSOURCE (Z_PK INTEGER PRIMARY KEY, ZBUNDLEID TEXT, ZDEVICEID TEXT)",
			"CREATE TABLE ZSTRUCTUREDMETADATA (Z_PK INTEGER PRIMARY KEY, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN TEXT)",
		])
		let tvID = "BB66DDD8-4A08-4B98-A894-81173E63161C"
		let now: @Sendable () -> Date = { TestSupport.date("2026-12-19T12:00:00Z") }
		let service = MacUsageService(home: home, now: now)
		try service.setDeviceAlias("Living Room TV", for: tvID)
		#expect(service.deviceAlias(for: tvID) == "Living Room TV")
		let renamed = try await service.devices()
		#expect(renamed.first { $0.id == tvID }?.name == "Living Room TV")
		let collection = try service.collect(in: DateInterval(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z")), readingRemoteDevices: false)
		#expect(collection.devices.first { $0.id == tvID }?.name == "Living Room TV")
		let reloaded = MacUsageService(home: home, now: now)
		#expect(try await reloaded.devices().first { $0.id == tvID }?.name == "Living Room TV")
		try service.setDeviceAlias("   ", for: tvID)
		#expect(try await service.devices().first { $0.id == tvID }?.name == "Synced Apple TV BB66DDD8")
	}

	@Test func snapshotStoreRoundTripAndReporting() async throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("ost-snapshot-\(UUID().uuidString).json")
		defer { try? FileManager.default.removeItem(at: url) }
		let devices = [DeviceInfo(id: DeviceInfo.localID, name: "Test iPhone", model: "iPhone", platform: "iOS", isLocal: true)]
		let sample = UsageSample(kind: .application, identifier: "all", name: "All applications", deviceID: DeviceInfo.localID, start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-19T02:00:00Z"), source: "deviceactivity.estimate", isEstimate: true)
		let snapshot = UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-19T10:00:00Z"), samples: [sample], devices: devices, sources: [], notes: ["estimate"])
		try SnapshotStore.write(snapshot, to: url)
		let loaded = try SnapshotStore.read(from: url)
		#expect(loaded.samples.count == 1)
		let reporting = SnapshotReporting(snapshotURL: url)
		let report = try await reporting.report(for: UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-19T12:00:00Z"), thresholdSeconds: 3600))
		#expect(abs(report.totalSeconds - 7200) < 0.001)
		#expect(report.totalIsEstimate)
		#expect(report.threshold?.exceeded == true)
		let missing = SnapshotReporting(snapshotURL: url.appendingPathExtension("missing"))
		do {
			_ = try await missing.report(for: UsageQuery(start: Date(), end: Date()))
			Issue.record("Expected snapshotMissing")
		} catch let error as LibreScreenTimeError {
			if case .snapshotMissing = error {} else { Issue.record("Wrong error: \(error)") }
		}
	}
}
