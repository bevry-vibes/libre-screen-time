import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct RetentionAndWeeklyTests {
	@Test func retentionCutoffsMatchOptions() {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		let now = TestSupport.date("2026-12-20T10:00:00Z")
		#expect(RetentionPolicy.unlimited.cutoff(now: now, calendar: calendar) == nil)
		#expect(RetentionPolicy.today.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-12-20T00:00:00Z"))
		#expect(RetentionPolicy.threeDays.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-12-18T00:00:00Z"))
		#expect(RetentionPolicy.oneWeek.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-12-14T00:00:00Z"))
		#expect(RetentionPolicy.twoWeeks.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-12-07T00:00:00Z"))
		#expect(RetentionPolicy.threeWeeks.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-11-30T00:00:00Z"))
		#expect(RetentionPolicy.oneMonth.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-11-20T00:00:00Z"))
		#expect(RetentionPolicy.threeMonths.cutoff(now: now, calendar: calendar) == TestSupport.date("2026-09-20T00:00:00Z"))
		#expect(RetentionPolicy.allCases.map(\.title) == ["Unlimited", "3 months", "1 month", "3 weeks", "2 weeks", "1 week", "3 days", "Today"])
	}

	@Test func retentionStorePersistsAndLastWriterWins() throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("lst-retention-\(UUID().uuidString).json")
		defer { try? FileManager.default.removeItem(at: url) }
		let t0 = TestSupport.date("2026-12-20T00:00:00Z")
		let store = RetentionStore(url: url, now: { t0 })
		#expect(store.policy() == .unlimited)
		#expect(store.setting().updatedAt == Date(timeIntervalSince1970: 0))
		let saved = try store.setPolicy(.oneWeek)
		#expect(saved.policy == .oneWeek)
		#expect(saved.updatedAt == t0)
		let reloaded = RetentionStore(url: url, now: { t0 })
		#expect(reloaded.policy() == .oneWeek)
		let older = RetentionSetting(policy: .today, updatedAt: t0.addingTimeInterval(-10))
		let ignored = reloaded.applySynced(older)
		#expect(!ignored.changed)
		#expect(ignored.setting.policy == .oneWeek)
		let newer = RetentionSetting(policy: .threeMonths, updatedAt: t0.addingTimeInterval(30))
		let applied = reloaded.applySynced(newer)
		#expect(applied.changed)
		#expect(applied.setting.policy == .threeMonths)
		#expect(RetentionStore(url: url).policy() == .threeMonths)
	}

	@Test func weekReportBucketsDaysAndAverages() {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		calendar.locale = Locale(identifier: "en_US_POSIX")
		calendar.firstWeekday = 1
		let weekStart = TestSupport.date("2026-12-13T00:00:00Z")
		let devices = [
			DeviceInfo(id: DeviceInfo.localID, name: "Test Mac", model: "Mac", platform: "macOS", isLocal: true),
			DeviceInfo(id: "phone-1", name: "Test iPhone", model: "iPhone", platform: "iOS", isLocal: false),
		]
		let samples = [
			TestSupport.sample(id: "com.example.a", name: "App A", start: "2026-12-14T10:00:00Z", end: "2026-12-14T11:00:00Z"),
			TestSupport.sample(id: "com.example.a", name: "App A", start: "2026-12-15T09:00:00Z", end: "2026-12-15T09:30:00Z", device: "phone-1", deviceName: "Test iPhone"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-15T10:00:00Z", end: "2026-12-15T10:20:00Z", device: "phone-1", browserID: "com.apple.mobilesafari"),
			TestSupport.sample(id: "com.example.b", name: "App B", start: "2026-12-16T08:00:00Z", end: "2026-12-16T08:30:00Z"),
		]
		let query = UsageQuery(start: weekStart, end: TestSupport.date("2026-12-20T00:00:00Z"))
		let week = UsageAnalytics.weekReport(samples: samples, devices: devices, query: query, weekStart: weekStart, generatedAt: TestSupport.date("2026-12-20T10:00:00Z"), calendar: calendar)
		#expect(week.days.count == 7)
		#expect(abs(week.days[0].seconds) < 0.001)
		#expect(abs(week.days[1].seconds - 3600) < 0.001)
		#expect(abs(week.days[2].seconds - 1800) < 0.001)
		#expect(abs((week.days[2].deviceSeconds["phone-1"] ?? 0) - 1800) < 0.001)
		#expect(abs(week.days[3].seconds - 1800) < 0.001)
		#expect(abs(week.report.totalSeconds - 7200) < 0.001)
		#expect(week.report.applications.count == 2)
		#expect(abs((week.report.applications.first?.seconds ?? 0) - 5400) < 0.001)
		#expect(abs(week.totalSeconds(selectedDeviceIDs: ["phone-1"]) - 1800) < 0.001)
		#expect(abs(week.averageSeconds(now: TestSupport.date("2026-12-20T10:00:00Z"), calendar: calendar) - 7200.0 / 7.0) < 0.001)
		#expect(UsageWeekCalendar.averageDivisor(weekStart: weekStart, now: TestSupport.date("2026-12-15T12:00:00Z"), calendar: calendar) == 3)
		#expect(UsageWeekCalendar.rangeLabel(startingAt: weekStart, calendar: calendar) == "13 – 19 Dec 2026")
		#expect(UsageWeekCalendar.weekStart(for: TestSupport.date("2026-12-15T12:00:00Z"), calendar: calendar) == weekStart)
	}

	@Test func macUsageServiceEnforcesRetentionAndPerDaySources() async throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ost-retention-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let now = TestSupport.date("2026-12-19T12:00:00Z")
		let cutoff = RetentionPolicy.threeDays.cutoff(now: now, calendar: .current)!
		let oldStart = TimeSupport.coreData(TestSupport.date("2026-12-10T09:00:00Z"))
		let knowledgeStart = TimeSupport.coreData(TestSupport.date("2026-12-18T09:00:00Z"))
		let biomeDayKnowledgeStart = TimeSupport.coreData(TestSupport.date("2026-12-19T09:00:00Z"))
		let dbURL = home.appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db")
		let statements = [
			"CREATE TABLE ZOBJECT (Z_PK INTEGER PRIMARY KEY, ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZENDDATE REAL, ZSTRUCTUREDMETADATA INTEGER, ZSOURCE INTEGER)",
			"CREATE TABLE ZSOURCE (Z_PK INTEGER PRIMARY KEY, ZBUNDLEID TEXT, ZDEVICEID TEXT)",
			"CREATE TABLE ZSTRUCTUREDMETADATA (Z_PK INTEGER PRIMARY KEY, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN TEXT)",
			"INSERT INTO ZSOURCE (Z_PK, ZBUNDLEID, ZDEVICEID) VALUES (1, 'com.apple.Safari', NULL)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (1, '/app/usage', 'com.example.old', \(oldStart), \(oldStart + 3600), NULL, 1)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (2, '/app/usage', 'com.example.knowledge', \(knowledgeStart), \(knowledgeStart + 1200), NULL, 1)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (3, '/app/usage', 'com.example.knowledge', \(biomeDayKnowledgeStart), \(biomeDayKnowledgeStart + 600), NULL, 1)",
		]
		try SQLiteFixture.createKnowledgeDatabase(at: dbURL, statements: statements)

		let localDir = home.appendingPathComponent("Library/Biome/streams/restricted/ScreenTime.AppUsage/local")
		try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
		let eventStart = TestSupport.date("2026-12-19T10:00:00Z").timeIntervalSince1970
		func appEvent(starting: Bool, seconds: Double, bundle: String) -> Data {
			ProtobufEncoder.fieldVarint(1, starting ? 1 : 0)
				.appendingProtobuf(ProtobufEncoder.fieldDouble(2, seconds))
				.appendingProtobuf(ProtobufEncoder.fieldString(3, bundle))
				.appendingProtobuf(ProtobufEncoder.fieldVarint(5, 1))
		}
		let data = SEGBBuilder.build(entries: [
			.init(payload: appEvent(starting: true, seconds: eventStart, bundle: "com.example.biome"), state: 1, stamp: 0),
			.init(payload: appEvent(starting: false, seconds: eventStart + 900, bundle: "com.example.biome"), state: 1, stamp: 0),
		], creation: TestSupport.date("2026-12-19T10:00:00Z"))
		let micros = UInt64(TimeSupport.coreData(TestSupport.date("2026-12-19T10:00:00Z")) * 1_000_000)
		try data.write(to: localDir.appendingPathComponent(String(micros)))

		let retentionURL = LibreScreenTimePaths.defaultRetentionURL(home: home)
		let store = RetentionStore(url: retentionURL, now: { now })
		try store.setPolicy(.threeDays, at: now)
		let service = MacUsageService(home: home, now: { now }, retention: store)
		let limitedQuery = UsageQuery(start: TestSupport.date("2026-12-10T00:00:00Z"), end: now)
		let limited = try await service.report(for: limitedQuery)
		#expect(abs(limited.totalSeconds - 2100) < 0.001)
		#expect(limited.applications.contains { $0.identifier == "com.example.old" } == false)
		#expect(abs((limited.applications.first { $0.identifier == "com.example.knowledge" }?.seconds ?? 0) - 1200) < 0.001)
		#expect(abs((limited.applications.first { $0.identifier == "com.example.biome" }?.seconds ?? 0) - 900) < 0.001)
		#expect(service.oldestRetainedDay(now: now) == cutoff)
		let snapshot = try service.makeSnapshot(in: DateInterval(start: TestSupport.date("2026-12-10T00:00:00Z"), end: now))
		#expect(snapshot.samples.count == 2)
		let weekStart = UsageWeekCalendar.weekStart(for: TestSupport.date("2026-12-18T12:00:00Z"))
		let week = try await service.weekReport(for: UsageQuery(start: weekStart, end: now), weekStart: weekStart)
		#expect(week.days.count == 7)
		#expect(abs(week.report.totalSeconds - 2100) < 0.001)

		try store.setPolicy(.unlimited, at: now.addingTimeInterval(1))
		let unlimited = try await service.report(for: limitedQuery)
		#expect(abs(unlimited.totalSeconds - 5700) < 0.001)
		#expect(abs((unlimited.applications.first { $0.identifier == "com.example.old" }?.seconds ?? 0) - 3600) < 0.001)
		#expect(service.oldestRetainedDay(now: now) == TestSupport.date("2026-12-10T09:00:00Z"))
	}
}
