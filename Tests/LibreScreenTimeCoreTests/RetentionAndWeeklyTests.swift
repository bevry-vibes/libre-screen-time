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
		let timeline = try await service.calendarTimeline(now: now)
		#expect(timeline.months.map(\.monthStart) == [UsageCalendar.monthStart(for: now)])
		#expect(timeline.firstUsageDay == Calendar.current.startOfDay(for: TestSupport.date("2026-12-10T09:00:00Z")))
		#expect(timeline.weeks.first?.weekStart == UsageWeekCalendar.weekStart(for: TestSupport.date("2026-12-10T09:00:00Z")))
		#expect(timeline.weeks.last?.weekStart == UsageWeekCalendar.weekStart(for: now))
		#expect(abs((timeline.day(for: TestSupport.date("2026-12-19T12:00:00Z"))?.seconds ?? 0) - 900) < 0.001)
	}
	@Test func calendarTimelineSharesBoundaryWeeksAndPicksMajorityVisibleMonth() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		calendar.locale = Locale(identifier: "en_US_POSIX")
		calendar.firstWeekday = 1
		let nov = TestSupport.date("2026-11-01T00:00:00Z")
		let dec = TestSupport.date("2026-12-01T00:00:00Z")
		let months = UsageCalendar.timelineMonths(from: nov, through: dec, calendar: calendar)
		#expect(months.count == 2)
		#expect(months[0].weekStarts.count == 5)
		#expect(months[1].weekStarts.count == 5)
		let weeks = UsageCalendar.timelineWeeks(from: nov, through: dec, calendar: calendar)
		#expect(weeks.count == 9)
		#expect(weeks.first?.weekStart == nov)
		#expect(weeks.last?.weekStart == TestSupport.date("2026-12-27T00:00:00Z"))
		#expect(weeks.map(\.weekStart) == weeks.map(\.weekStart).sorted())
		#expect(Set(weeks.map(\.weekStart)).count == weeks.count)
		let boundaryWeek = weeks.first { $0.weekStart == TestSupport.date("2026-11-29T00:00:00Z") }!
		#expect(UsageCalendar.ownerMonthStart(for: boundaryWeek, calendar: calendar) == dec)
		#expect(UsageCalendar.ownerMonthStart(for: weeks[0], calendar: calendar) == nov)
		#expect(UsageCalendar.monthName(startingAt: dec, calendar: calendar) == "December")
		var mondayCalendar = calendar
		mondayCalendar.firstWeekday = 2
		let mondayBlocks = UsageCalendarTimeline(
			months: UsageCalendar.timelineMonths(from: nov, through: dec, calendar: mondayCalendar),
			weeks: UsageCalendar.timelineWeeks(from: nov, through: dec, calendar: mondayCalendar),
			days: []
		).monthBlocks(calendar: mondayCalendar)
		#expect(mondayBlocks.count == 2)
		#expect(mondayBlocks[0].monthStart == nov)
		#expect(mondayBlocks[0].weekStarts == [
			TestSupport.date("2026-10-26T00:00:00Z"),
			TestSupport.date("2026-11-02T00:00:00Z"),
			TestSupport.date("2026-11-09T00:00:00Z"),
			TestSupport.date("2026-11-16T00:00:00Z"),
			TestSupport.date("2026-11-23T00:00:00Z"),
		])
		#expect(mondayBlocks[1].monthStart == dec)
		#expect(mondayBlocks[1].weekStarts == [
			TestSupport.date("2026-11-30T00:00:00Z"),
			TestSupport.date("2026-12-07T00:00:00Z"),
			TestSupport.date("2026-12-14T00:00:00Z"),
			TestSupport.date("2026-12-21T00:00:00Z"),
			TestSupport.date("2026-12-28T00:00:00Z"),
		])

		let samples = [
			TestSupport.sample(id: "com.example.a", start: "2026-11-30T10:00:00Z", end: "2026-11-30T11:00:00Z"),
			TestSupport.sample(id: "com.example.a", start: "2026-12-15T10:00:00Z", end: "2026-12-15T11:30:00Z"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-15T10:00:00Z", end: "2026-12-15T10:30:00Z", browserID: "com.apple.Safari"),
		]
		let query = UsageQuery(start: nov, end: TestSupport.date("2026-12-22T10:00:00Z"))
		let trimmed = UsageCalendar.timelineWeeks(startingAt: TestSupport.date("2026-11-23T12:00:00Z"), through: TestSupport.date("2026-12-22T12:00:00Z"), calendar: calendar)
		#expect(trimmed.map(\.weekStart) == [
			TestSupport.date("2026-11-22T00:00:00Z"),
			TestSupport.date("2026-11-29T00:00:00Z"),
			TestSupport.date("2026-12-06T00:00:00Z"),
			TestSupport.date("2026-12-13T00:00:00Z"),
			TestSupport.date("2026-12-20T00:00:00Z"),
		])
		let timeline = UsageAnalytics.calendarTimeline(samples: samples, devices: [], query: query, earliestDay: nov, latestDay: TestSupport.date("2026-12-22T10:00:00Z"), generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), calendar: calendar)
		#expect(timeline.earliestMonthStart == nov)
		#expect(timeline.latestMonthStart == dec)
		#expect(timeline.weeks.count == 8)
		#expect(timeline.days.count == 56)
		#expect(timeline.days.first?.date == nov)
		#expect(timeline.days.last?.date == TestSupport.date("2026-12-26T00:00:00Z"))
		#expect(timeline.firstUsageDay == TestSupport.date("2026-11-30T00:00:00Z"))
		#expect(abs((timeline.day(for: TestSupport.date("2026-11-30T12:00:00Z"), calendar: calendar)?.seconds ?? 0) - 3600) < 0.001)
		#expect(abs((timeline.day(for: TestSupport.date("2026-12-15T12:00:00Z"), calendar: calendar)?.seconds ?? 0) - 5400) < 0.001)
		#expect(timeline.weeks(forMonthStartingAt: nov, calendar: calendar).count == 5)
		#expect(timeline.weeks(forMonthStartingAt: dec, calendar: calendar).count == 4)
		let timelineBlocks = timeline.monthBlocks(calendar: calendar)
		#expect(timelineBlocks.count == 2)
		#expect(timelineBlocks[0].monthStart == nov)
		#expect(timelineBlocks[0].weekStarts.count == 4)
		#expect(timelineBlocks[1].monthStart == dec)
		#expect(timelineBlocks[1].weekStarts.count == 4)
		#expect(timeline.monthBlock(forMonthStartingAt: dec, calendar: calendar)?.weekStarts == timelineBlocks[1].weekStarts)

		let weights: [Date: Double] = [
			weeks[4].weekStart: 1,
			weeks[5].weekStart: 1,
			weeks[6].weekStart: 1,
			weeks[7].weekStart: 1,
			weeks[8].weekStart: 1,
		]
		#expect(UsageCalendar.majorityVisibleMonth(visibleWeekWeights: weights, weeks: weeks, current: nov, calendar: calendar) == dec)
		#expect(UsageCalendar.majorityVisibleMonth(visibleWeekWeights: weights, weeks: weeks, current: dec, calendar: calendar) == dec)
		// A tie keeps the current month until another month has strictly more visible weeks.
		let tie: [Date: Double] = [
			weeks[1].weekStart: 1,
			weeks[2].weekStart: 1,
			weeks[4].weekStart: 1,
			weeks[5].weekStart: 1,
		]
		#expect(UsageCalendar.majorityVisibleMonth(visibleWeekWeights: tie, weeks: weeks, current: dec, calendar: calendar) == dec)
		var novMajority = tie
		novMajority[weeks[5].weekStart] = 0.9
		#expect(UsageCalendar.majorityVisibleMonth(visibleWeekWeights: novMajority, weeks: weeks, current: dec, calendar: calendar) == nov)
		var decMajority = tie
		decMajority[weeks[1].weekStart] = 0.5
		#expect(UsageCalendar.majorityVisibleMonth(visibleWeekWeights: decMajority, weeks: weeks, current: nov, calendar: calendar) == dec)
		#expect(UsageCalendar.majorityVisibleMonth(visibleWeekWeights: [:], weeks: weeks, current: nov, calendar: calendar) == nov)
	}

	@Test func monthRangeLabelUsesAvailableDataBounds() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		calendar.locale = Locale(identifier: "en_US_POSIX")
		let nov = TestSupport.date("2026-11-01T00:00:00Z")
		let dec = TestSupport.date("2026-12-01T00:00:00Z")
		let now = TestSupport.date("2026-12-22T10:00:00Z")
		#expect(UsageCalendar.monthRangeLabel(startingAt: nov, earliestDay: TestSupport.date("2026-11-23T15:58:00Z"), now: now, calendar: calendar) == "23 – 30 Nov 2026")
		#expect(UsageCalendar.monthRangeLabel(startingAt: dec, earliestDay: TestSupport.date("2026-11-23T15:58:00Z"), now: now, calendar: calendar) == "1 – 22 Dec 2026")
		#expect(UsageCalendar.monthRangeLabel(startingAt: dec, earliestDay: TestSupport.date("2026-12-22T08:00:00Z"), now: now, calendar: calendar) == "22 Dec 2026")
		#expect(UsageCalendar.isAlternateMonth(nov, relativeTo: nov, calendar: calendar))
		#expect(!UsageCalendar.isAlternateMonth(dec, relativeTo: nov, calendar: calendar))
		#expect(UsageCalendar.isAlternateMonth(TestSupport.date("2027-01-01T00:00:00Z"), relativeTo: nov, calendar: calendar))
	}

	@Test func timelinePeriodAveragesCoverMonthWeekAndDay() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		let nov29 = TestSupport.date("2026-11-29T00:00:00Z")
		let dec5 = TestSupport.date("2026-12-05T00:00:00Z")
		var days: [UsageDayBucket] = []
		for offset in 0..<7 {
			let date = calendar.date(byAdding: .day, value: offset, to: nov29)!
			days.append(UsageDayBucket(date: date, seconds: 3600, deviceSeconds: ["a": 3600]))
		}
		let timeline = UsageCalendarTimeline(months: [], weeks: [], days: days)
		let averages = timeline.periodAverages(from: nov29, through: dec5, calendar: calendar)
		#expect(abs(averages.dailySeconds - 3600) < 0.001)
		#expect(abs(averages.weeklySeconds - 25200) < 0.001)
		let expectedMonthly = 25200.0 / (2.0 / 30.0 + 5.0 / 31.0)
		#expect(abs(averages.monthlySeconds - expectedMonthly) < 0.001, "actual \(averages.monthlySeconds) expected \(expectedMonthly)")
		let filtered = timeline.periodAverages(from: nov29, through: dec5, selectedDeviceIDs: ["a"], calendar: calendar)
		#expect(abs(filtered.dailySeconds - 3600) < 0.001)
		let none = timeline.periodAverages(from: nov29, through: dec5, selectedDeviceIDs: ["missing"], calendar: calendar)
		#expect(none == .zero)
	}

	@Test func weekdaySelectionAggregatesOnlyMatchingWeekdays() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		calendar.locale = Locale(identifier: "en_US_POSIX")
		let nov23 = TestSupport.date("2026-11-23T00:00:00Z")
		let dec22 = TestSupport.date("2026-12-22T00:00:00Z")
		let dates = UsageCalendar.weekdayDates(forWeekday: 4, from: nov23, through: dec22, calendar: calendar)
		#expect(dates.count == 4)
		#expect(UsageCalendar.weekdayPluralName(forWeekday: 4, calendar: calendar) == "Wednesdays")
		#expect(UsageCalendar.weekdayDatesLabel(forWeekday: 4, from: nov23, through: dec22, calendar: calendar) == "25 Nov; 2, 9, 16 Dec 2026")
		let weekStarts = (0..<5).compactMap { calendar.date(byAdding: .day, value: $0 * 7, to: nov23) }
		#expect(UsageCalendar.weeksLabel(forWeekStarts: weekStarts, calendar: calendar) == "2026 W48 – 52")
		#expect(UsageCalendar.weeksLabel(forWeekStarts: [nov23], calendar: calendar) == "2026 W48")
		#expect(UsageCalendar.weeksLabel(forWeekStarts: [weekStarts[0], weekStarts[2]], calendar: calendar) == "2026 W48, 50")
		let novMonth = TestSupport.date("2026-11-01T00:00:00Z")
		let decMonth = TestSupport.date("2026-12-01T00:00:00Z")
		#expect(UsageCalendar.monthsLabel(forMonthStarts: [novMonth, decMonth], calendar: calendar) == "Nov – Dec 2026")
		#expect(UsageCalendar.weekdayDatesLabel(forWeekday: 4, from: TestSupport.date("2025-12-24T00:00:00Z"), through: TestSupport.date("2026-01-07T00:00:00Z"), calendar: calendar) == "24, 31 Dec 2025; 7 Jan 2026")
		#expect(UsageCalendar.majorityMonth(forWeekday: 4, from: nov23, through: dec22, calendar: calendar) == decMonth)
		func sample(identifier: String, start: String, end: String) -> UsageSample {
			UsageSample(kind: .application, identifier: identifier, start: TestSupport.date(start), end: TestSupport.date(end), source: "test")
		}
		let samples = [
			sample(identifier: "app.a", start: "2026-11-25T10:00:00Z", end: "2026-11-25T11:00:00Z"),
			sample(identifier: "app.b", start: "2026-12-01T10:00:00Z", end: "2026-12-01T12:00:00Z"),
			sample(identifier: "app.b", start: "2026-12-15T23:30:00Z", end: "2026-12-16T00:30:00Z"),
			sample(identifier: "app.a", start: "2026-12-16T01:00:00Z", end: "2026-12-16T01:30:00Z")
		]
		let report = UsageAnalytics.weekdayReport(
			samples: samples,
			devices: [],
			query: UsageQuery(start: nov23, end: dec22),
			weekday: 4,
			earliestDay: nov23,
			latestDay: dec22,
			generatedAt: dec22,
			calendar: calendar
		)
		#expect(abs(report.totalSeconds - 7200) < 0.01)
		let appA = report.applications.first { $0.identifier == "app.a" }
		let appB = report.applications.first { $0.identifier == "app.b" }
		#expect(abs((appA?.seconds ?? 0) - 5400) < 0.01)
		#expect(abs((appB?.seconds ?? 0) - 1800) < 0.01)
		#expect(UsageCalendarSelection.weekday(4).selectedWeekday == 4)
	}

	@Test func monthCalendarAndMonthReportBucketAllDays() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(secondsFromGMT: 0)!
		calendar.locale = Locale(identifier: "en_US_POSIX")
		calendar.firstWeekday = 2
		let monthStart = TestSupport.date("2026-12-01T00:00:00Z")
		let monthEnd = UsageCalendar.monthEnd(startingAt: monthStart, calendar: calendar)
		#expect(monthEnd == TestSupport.date("2027-01-01T00:00:00Z"))
		let weeks = UsageCalendar.weeks(forMonthStartingAt: monthStart, calendar: calendar)
		#expect(weeks.count == 5)
		#expect(weeks[0].weekStart == TestSupport.date("2026-11-30T00:00:00Z"))
		#expect(weeks[0].weekNumber == 49)
		#expect(weeks[0].days.first?.inMonth == false)
		#expect(weeks[0].days[1].date == monthStart)
		#expect(weeks[1].weekNumber == 50)
		#expect(weeks[2].weekStart == TestSupport.date("2026-12-14T00:00:00Z"))
		#expect(weeks[2].weekNumber == 51)
		#expect(weeks[4].days.last?.inMonth == false)
		#expect(UsageCalendar.daysInMonth(startingAt: monthStart, calendar: calendar).count == 31)
		#expect(UsageCalendar.elapsedDayCount(monthStart: monthStart, now: TestSupport.date("2026-12-22T10:00:00Z"), calendar: calendar) == 22)

		let samples = [
			TestSupport.sample(id: "com.example.prev", start: "2026-11-30T10:00:00Z", end: "2026-11-30T11:00:00Z"),
			TestSupport.sample(id: "com.example.a", start: "2026-12-01T10:00:00Z", end: "2026-12-01T11:00:00Z"),
			TestSupport.sample(id: "com.example.a", start: "2026-12-15T09:00:00Z", end: "2026-12-15T10:30:00Z"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-15T09:00:00Z", end: "2026-12-15T09:30:00Z", browserID: "com.apple.Safari"),
		]
		let query = UsageQuery(start: monthStart, end: TestSupport.date("2026-12-22T10:00:00Z"))
		let month = UsageAnalytics.monthReport(samples: samples, devices: [], query: query, monthStart: monthStart, generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), calendar: calendar)
		#expect(month.days.count == 31)
		#expect(month.calendarDays.count == 35)
		#expect(month.calendarDays.first?.date == TestSupport.date("2026-11-30T00:00:00Z"))
		#expect(abs((month.calendarDays.first?.seconds ?? 0) - 3600) < 0.001)
		#expect(month.calendarDays.last?.date == TestSupport.date("2027-01-03T00:00:00Z"))
		#expect(month.weeks.count == 5)
		#expect(month.report.websites.first?.identifier == "github.com")
		#expect(abs((month.report.websites.first?.seconds ?? 0) - 1800) < 0.001)
		#expect(abs((month.bucket(for: TestSupport.date("2026-12-01T12:00:00Z"), calendar: calendar)?.seconds ?? 0) - 3600) < 0.001)
		#expect(abs((month.bucket(for: TestSupport.date("2026-12-15T12:00:00Z"), calendar: calendar)?.seconds ?? 0) - 5400) < 0.001)
		#expect(abs(month.totalSeconds() - 9000) < 0.001)
		#expect(abs(month.averageSeconds(now: TestSupport.date("2026-12-22T10:00:00Z"), calendar: calendar) - 9000.0 / 22.0) < 0.001)
		#expect(month.report.applications.first?.seconds == 9000)
	}

	@Test func syncedSnapshotAppliesAliasesToDevicesAndSamples() throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("lst-macsync-alias-\(UUID().uuidString).json")
		defer { try? FileManager.default.removeItem(at: url) }
		let store = SyncedMacStore(url: url)
		let mac = PairedMac(macPublicKey: "macpub", name: "Test Mac")
		let devices = [
			DeviceInfo(id: "mac-abc12345", name: "Test Mac", model: "Mac", platform: "macOS", isLocal: false),
			DeviceInfo(id: "phone-1", name: "Synced iPhone 96C9457C", model: "24C101", platform: "iOS", isLocal: false),
		]
		let sample = UsageSample(kind: .application, identifier: "com.example.app", name: "Example", deviceID: "phone-1", deviceName: "Synced iPhone 96C9457C", start: TestSupport.date("2026-12-22T09:00:00Z"), end: TestSupport.date("2026-12-22T10:00:00Z"), source: "test")
		let payload = SyncSnapshotPayload(generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), macDeviceID: "mac-abc12345", macName: "Test Mac", snapshot: UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), samples: [sample], devices: devices), retention: RetentionSetting(policy: .unlimited, updatedAt: TestSupport.date("2026-12-22T10:00:00Z")), deviceAliases: ["phone-1": "Ben's iPhone", "mac-abc12345": "Mac mini"])
		store.upsertPaired(mac)
		store.upsertSnapshot(SyncedMacSnapshot(macPublicKey: "macpub", macName: "Test Mac", syncedAt: TestSupport.date("2026-12-22T10:05:00Z"), payload: payload))
		let combined = store.combinedSnapshot(policy: .unlimited, now: TestSupport.date("2026-12-22T11:00:00Z"))
		#expect(combined?.devices.first { $0.id == "phone-1" }?.name == "Ben's iPhone")
		#expect(combined?.devices.first { $0.id == "mac-abc12345" }?.name == "Mac mini")
		#expect(combined?.samples.first?.deviceName == "Ben's iPhone")
	}

	@Test func knowledgeCWebVisitIsCappedAndClippedToBrowserForeground() async throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ost-webclip-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let dbURL = home.appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db")
		let startCD = TimeSupport.coreData(TestSupport.date("2026-12-15T10:00:00Z"))
		let statements = [
			"CREATE TABLE ZOBJECT (Z_PK INTEGER PRIMARY KEY, ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZENDDATE REAL, ZSTRUCTUREDMETADATA INTEGER, ZSOURCE INTEGER)",
			"CREATE TABLE ZSOURCE (Z_PK INTEGER PRIMARY KEY, ZBUNDLEID TEXT, ZDEVICEID TEXT)",
			"CREATE TABLE ZSTRUCTUREDMETADATA (Z_PK INTEGER PRIMARY KEY, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN TEXT)",
			"INSERT INTO ZSOURCE (Z_PK, ZBUNDLEID, ZDEVICEID) VALUES (1, 'com.apple.Safari', NULL)",
			"INSERT INTO ZSTRUCTUREDMETADATA (Z_PK, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN) VALUES (1, 'productionresultssa12.blob.core.windows.net')",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (1, '/app/usage', 'com.apple.Safari', \(startCD), \(startCD + 1800), NULL, 1)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (2, '/app/webUsage', 'com.apple.Safari', \(startCD), \(startCD + 10 * 3600), 1, 1)",
		]
		try SQLiteFixture.createKnowledgeDatabase(at: dbURL, statements: statements)
		let day = DateInterval(start: TestSupport.date("2026-12-15T00:00:00Z"), end: TestSupport.date("2026-12-16T00:00:00Z"))
		let provider = KnowledgeCProvider(home: home)
		let raw = try provider.webSamples(in: day)
		#expect(raw.count == 1)
		#expect(abs((raw.first?.end.timeIntervalSince(raw.first?.start ?? Date()) ?? 0) - UsageAnalytics.maxWebsiteVisitDuration) < 0.001)
		let service = MacUsageService(home: home, now: { TestSupport.date("2026-12-15T23:00:00Z") })
		let report = try await service.report(for: UsageQuery(start: day.start, end: day.end))
		#expect(abs(report.totalSeconds - 1800) < 0.001)
		#expect(report.websites.first?.identifier == "productionresultssa12.blob.core.windows.net")
		#expect(abs((report.websites.first?.seconds ?? 0) - 1800) < 0.001)
	}

	@Test func builtInNamesResolveFriendlyIdentifiers() {
		#expect(AppNameCatalog.builtInName(for: "com.kagi.assistant") == "Kagi Assistant")
		#expect(AppNameCatalog.builtInName(for: "com.devhd.feedly") == "Feedly")
		#expect(AppNameCatalog.builtInName(for: "com.apple.springboard.home-screen-open-folder") == "Home Screen")
		#expect(AppNameCatalog.builtInName(for: "com.apple.TVSettings") == "Settings")
		#expect(AppNameCatalog.builtInName(for: "com.apple.appleseed.FeedbackAssistant") == "Feedback Assistant")
		#expect(AppNameCatalog.builtInName(for: "com.kagimacOS.Kagi-Search") == "Kagi for Safari")
		#expect(AppNameCatalog.builtInName(for: "com.plex.PlexUpdater") == "Plex Media Server Updater")
		let sample = TestSupport.sample(id: "com.kagi.assistant", name: nil, start: "2026-12-22T09:00:00Z", end: "2026-12-22T09:30:00Z")
		let report = UsageAnalytics.report(samples: [sample], devices: [], query: UsageQuery(start: TestSupport.date("2026-12-22T00:00:00Z"), end: TestSupport.date("2026-12-23T00:00:00Z")))
		#expect(report.applications.first?.name == "Kagi Assistant")
	}

	@Test func hiddenDevicesPersistAndAreExcludedFromMacReports() async throws {
		let home = FileManager.default.temporaryDirectory.appendingPathComponent("ost-hidden-\(UUID().uuidString)", isDirectory: true)
		defer { try? FileManager.default.removeItem(at: home) }
		let dbURL = home.appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db")
		let start = TimeSupport.coreData(TestSupport.date("2026-12-22T09:00:00Z"))
		try SQLiteFixture.createKnowledgeDatabase(at: dbURL, statements: [
			"CREATE TABLE ZOBJECT (Z_PK INTEGER PRIMARY KEY, ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZENDDATE REAL, ZSTRUCTUREDMETADATA INTEGER, ZSOURCE INTEGER)",
			"CREATE TABLE ZSOURCE (Z_PK INTEGER PRIMARY KEY, ZBUNDLEID TEXT, ZDEVICEID TEXT)",
			"CREATE TABLE ZSTRUCTUREDMETADATA (Z_PK INTEGER PRIMARY KEY, Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN TEXT)",
			"INSERT INTO ZSOURCE (Z_PK, ZBUNDLEID, ZDEVICEID) VALUES (1, 'com.apple.Safari', NULL)",
			"INSERT INTO ZSOURCE (Z_PK, ZBUNDLEID, ZDEVICEID) VALUES (2, 'com.apple.mobilemail', 'hidden-phone')",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (1, '/app/usage', 'com.example.local', \(start), \(start + 600), NULL, 1)",
			"INSERT INTO ZOBJECT (Z_PK, ZSTREAMNAME, ZVALUESTRING, ZSTARTDATE, ZENDDATE, ZSTRUCTUREDMETADATA, ZSOURCE) VALUES (2, '/app/usage', 'com.apple.mobilemail', \(start), \(start + 1200), NULL, 2)",
		])
		let remoteDir = home.appendingPathComponent("Library/Biome/streams/restricted/App.InFocus/remote/hidden-phone")
		try FileManager.default.createDirectory(at: remoteDir, withIntermediateDirectories: true)
		let data = SEGBBuilder.build(entries: [.init(payload: Data([1, 2, 3]), state: 1, stamp: 0)], creation: TestSupport.date("2026-12-22T09:00:00Z"))
		try data.write(to: remoteDir.appendingPathComponent("800000000000000"))
		let hiddenURL = LibreScreenTimePaths.defaultHiddenDevicesURL(home: home)
		let hiddenStore = HiddenDeviceStore(url: hiddenURL)
		#expect(hiddenStore.hiddenDeviceIDs().isEmpty)
		try hiddenStore.hide("hidden-phone")
		#expect(HiddenDeviceStore(url: hiddenURL).isHidden("hidden-phone"))
		let now: @Sendable () -> Date = { TestSupport.date("2026-12-22T12:00:00Z") }
		let service = MacUsageService(home: home, now: now, hiddenDevices: HiddenDeviceStore(url: hiddenURL))
		let all = try await service.allDevices()
		#expect(all.contains { $0.id == "hidden-phone" })
		let visible = try await service.devices()
		#expect(visible.contains { $0.id == "hidden-phone" } == false)
		let query = UsageQuery(start: TestSupport.date("2026-12-22T00:00:00Z"), end: TestSupport.date("2026-12-23T00:00:00Z"))
		let report = try await service.report(for: query)
		#expect(abs(report.totalSeconds - 600) < 0.001)
		#expect(report.devices.contains { $0.deviceID == "hidden-phone" } == false)
		let suggestions = await service.suggestions()
		#expect(suggestions.devices.contains { $0.id == "hidden-phone" } == false)
		try hiddenStore.unhide("hidden-phone")
		let restored = try await service.report(for: query)
		#expect(abs(restored.totalSeconds - 1800) < 0.001)
		#expect(restored.devices.contains { $0.deviceID == "hidden-phone" })
	}

	@Test func syncedMacStoreFiltersHiddenDevices() throws {
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("lst-macsync-hidden-\(UUID().uuidString).json")
		defer { try? FileManager.default.removeItem(at: url) }
		let store = SyncedMacStore(url: url)
		let devices = [
			DeviceInfo(id: "mac-abc12345", name: "Test Mac", model: "Mac", platform: "macOS", isLocal: false),
			DeviceInfo(id: "phone-1", name: "Synced iPhone", model: "24C101", platform: "iOS", isLocal: false),
		]
		let samples = [
			UsageSample(kind: .application, identifier: "com.example.mac", name: "Mac App", deviceID: "mac-abc12345", deviceName: "Test Mac", start: TestSupport.date("2026-12-22T09:00:00Z"), end: TestSupport.date("2026-12-22T10:00:00Z"), source: "test"),
			UsageSample(kind: .application, identifier: "com.example.phone", name: "Phone App", deviceID: "phone-1", deviceName: "Synced iPhone", start: TestSupport.date("2026-12-22T09:00:00Z"), end: TestSupport.date("2026-12-22T09:30:00Z"), source: "test"),
		]
		let payload = SyncSnapshotPayload(generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), macDeviceID: "mac-abc12345", macName: "Test Mac", snapshot: UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), samples: samples, devices: devices))
		store.upsertSnapshot(SyncedMacSnapshot(macPublicKey: "macpub", macName: "Test Mac", syncedAt: TestSupport.date("2026-12-22T10:05:00Z"), payload: payload))
		let combined = store.combinedSnapshot(hiddenDeviceIDs: ["phone-1"])
		#expect(combined?.devices.map(\.id) == ["mac-abc12345"])
		#expect(combined?.samples.map(\.identifier) == ["com.example.mac"])
	}

}
