import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct FormatsTests {
	@Test func protobufDecodesFields() {
		var payload = ProtobufEncoder.fieldVarint(1, 1)
		payload.append(ProtobufEncoder.fieldDouble(2, 1_700_000_000.5))
		payload.append(ProtobufEncoder.fieldString(3, "com.example.app"))
		payload.append(ProtobufEncoder.fieldVarint(5, 0))
		let fields = Protobuf.decode(payload)
		#expect(Protobuf.integer(fields, 1) == 1)
		#expect(Protobuf.double(fields, 2) == 1_700_000_000.5)
		#expect(Protobuf.string(fields, 3) == "com.example.app")
		#expect(Protobuf.integer(fields, 5) == 0)
	}

	@Test func segbParsesWrittenEntriesAndChecksums() {
		let payloadA = ProtobufEncoder.fieldVarint(1, 1).appendingProtobuf(ProtobufEncoder.fieldDouble(2, 100).appendingProtobuf(ProtobufEncoder.fieldString(3, "com.a")))
		let payloadB = ProtobufEncoder.fieldVarint(1, 0).appendingProtobuf(ProtobufEncoder.fieldDouble(2, 200).appendingProtobuf(ProtobufEncoder.fieldString(3, "com.a")))
		let data = SEGBBuilder.build(entries: [
			.init(payload: payloadA, state: 1, stamp: 10),
			.init(payload: payloadB, state: 1, stamp: 20, corruptChecksum: true),
			.init(payload: payloadA, state: 3, stamp: 30),
		])
		let records = SEGBParser.records(in: data)
		#expect(records.count == 3)
		#expect(records[0].state == .written)
		#expect(records[0].checksumMatches)
		#expect(records[0].payload == payloadA)
		#expect(records[1].state == .written)
		#expect(!records[1].checksumMatches)
		#expect(records[2].state == .deleted)
		#expect(SEGBParser.records(in: Data("NOPE".utf8)).isEmpty)
	}

	@Test func biomeDecoderReadsEvents() {
		let payload = ProtobufEncoder.fieldVarint(1, 1)
			.appendingProtobuf(ProtobufEncoder.fieldDouble(2, 1_700_000_000))
			.appendingProtobuf(ProtobufEncoder.fieldString(3, "com.example.app"))
			.appendingProtobuf(ProtobufEncoder.fieldVarint(5, 1))
		let event = BiomeDecoder.screenTimeAppUsageEvent(from: payload)
		#expect(event?.bundleID == "com.example.app")
		#expect(event?.starting == true)
		#expect(event?.trusted == true)
		#expect(event?.date.timeIntervalSince1970 == 1_700_000_000)

		let inFocus = ProtobufEncoder.fieldVarint(2, 1)
			.appendingProtobuf(ProtobufEncoder.fieldVarint(3, 0))
			.appendingProtobuf(ProtobufEncoder.fieldDouble(4, 800_000_000))
			.appendingProtobuf(ProtobufEncoder.fieldString(6, "com.example.phone"))
		let focusEvent = BiomeDecoder.inFocusEvent(from: inFocus)
		#expect(focusEvent?.bundleID == "com.example.phone")
		#expect(focusEvent?.starting == false)
		#expect(focusEvent?.date.timeIntervalSinceReferenceDate == 800_000_000)
	}

	@Test func spellsPairEventsAndCapOpenSpells() {
		let base = Date(timeIntervalSince1970: 1_700_000_000)
		let events = [
			BiomeEvent(bundleID: "com.a", date: base, starting: true),
			BiomeEvent(bundleID: "com.a", date: base.addingTimeInterval(60), starting: false),
			BiomeEvent(bundleID: "com.b", date: base.addingTimeInterval(100), starting: true),
			BiomeEvent(bundleID: "com.c", date: base.addingTimeInterval(200), starting: true),
			BiomeEvent(bundleID: "com.c", date: base.addingTimeInterval(260), starting: false),
		]
		let spells = BiomeProvider.spells(from: events, now: base.addingTimeInterval(10_000))
		#expect(spells.count == 3)
		#expect(spells[0].bundleID == "com.a")
		#expect(spells[0].end.timeIntervalSince(spells[0].start) == 60)
		#expect(spells[1].bundleID == "com.b")
		#expect(spells[1].end.timeIntervalSince(spells[1].start) == 100)
		#expect(spells[2].bundleID == "com.c")
		#expect(spells[2].end.timeIntervalSince(spells[2].start) == 60)

		let capped = BiomeProvider.spells(from: [BiomeEvent(bundleID: "com.open", date: base, starting: true)], now: base.addingTimeInterval(10_000))
		#expect(capped.count == 1)
		#expect(capped[0].end.timeIntervalSince(capped[0].start) == 1800)
	}

	@Test func biomeWebUsageBuildsVisits() {
		let baseCoreData = TimeSupport.coreData(Date(timeIntervalSince1970: 1_700_000_000))
		func payload(uuid: String, time: Double, type: UInt64, domain: String, bundle: String) -> Data {
			ProtobufEncoder.fieldString(1, uuid)
				.appendingProtobuf(ProtobufEncoder.fieldDouble(2, time))
				.appendingProtobuf(ProtobufEncoder.fieldVarint(3, type))
				.appendingProtobuf(ProtobufEncoder.fieldString(4, "https://\(domain)/"))
				.appendingProtobuf(ProtobufEncoder.fieldString(5, domain))
				.appendingProtobuf(ProtobufEncoder.fieldString(6, bundle))
		}
		let records = [
			SEGBRecord(state: .written, stamp: Date(), payload: payload(uuid: "a", time: baseCoreData, type: 3, domain: "github.com", bundle: "com.apple.Safari"), checksumMatches: true),
			SEGBRecord(state: .written, stamp: Date(), payload: payload(uuid: "a", time: baseCoreData + 90, type: 1, domain: "github.com", bundle: "com.apple.Safari"), checksumMatches: true),
			SEGBRecord(state: .deleted, stamp: Date(), payload: payload(uuid: "b", time: baseCoreData, type: 3, domain: "example.com", bundle: "com.apple.Safari"), checksumMatches: true),
		]
		let interval = DateInterval(start: Date(timeIntervalSince1970: 1_699_999_000), end: Date(timeIntervalSince1970: 1_700_010_000))
		let samples = BiomeDecoder.webUsageSamples(from: records, in: interval, now: Date(timeIntervalSince1970: 1_700_020_000))
		#expect(samples.count == 1)
		#expect(samples.first?.identifier == "github.com")
		#expect(samples.first?.browserID == "com.apple.Safari")
		#expect(abs((samples.first?.duration ?? 0) - 90) < 0.001)
	}

	@Test func timeSupportParsesAndFormats() throws {
		#expect(TimeSupport.parseDurationText("2h") == 7200)
		#expect(TimeSupport.parseDurationText("1h30m") == 5400)
		#expect(TimeSupport.parseDurationText("90m") == 5400)
		#expect(TimeSupport.parseDurationText("45s") == 45)
		#expect(TimeSupport.parseDurationText("bad") == nil)
		#expect(TimeSupport.formatDuration(0) == "0s")
		#expect(TimeSupport.formatDuration(90) == "1m 30s")
		#expect(TimeSupport.formatDuration(3660) == "1h 01m")
		#expect(UsageCalendarFormatting.compactCellDuration(0) == "0s")
		#expect(UsageCalendarFormatting.compactCellDuration(45) == "45s")
		#expect(UsageCalendarFormatting.compactCellDuration(32 * 60) == "32m")
		#expect(UsageCalendarFormatting.compactCellDuration(3600) == "1h")
		#expect(UsageCalendarFormatting.compactCellDuration(6600) == "1h")
		#expect(UsageCalendarFormatting.compactCellDuration(7 * 3600 + 39 * 60) == "7h")
		#expect(UsageCalendarFormatting.fullDayDuration(0) == "0s")
		#expect(UsageCalendarFormatting.fullDayDuration(45) == "45s")
		#expect(UsageCalendarFormatting.fullDayDuration(32 * 60) == "0h 32m")
		#expect(UsageCalendarFormatting.fullDayDuration(3600) == "1h 0m")
		#expect(UsageCalendarFormatting.fullDayDuration(6600) == "1h 50m")
		#expect(UsageCalendarFormatting.fullDayDuration(7 * 3600 + 39 * 60) == "7h 39m")
		#expect(!UsageCalendarFormatting.hasNonDualUnitDay([7 * 3600 + 39 * 60, 6600]))
		#expect(UsageCalendarFormatting.hasNonDualUnitDay([7 * 3600 + 39 * 60, 0]))
		#expect(UsageCalendarFormatting.hasNonDualUnitDay([7 * 3600 + 39 * 60, 3600]))
		#expect(UsageCalendarFormatting.hasNonDualUnitDay([7 * 3600 + 39 * 60, 32 * 60]))
		#expect(UsageCalendar.columnOrder(selectableWeekdays: [2, 3, 4, 5, 6, 7, 1]) == [.months, .weeks, .weekday(2), .weekday(3), .weekday(4), .weekday(5), .weekday(6), .weekday(7), .weekday(1)])
		#expect(UsageCalendarSelection.months.column == .months)
		#expect(UsageCalendarSelection.weeks.column == .weeks)
		#expect(UsageCalendarSelection.weekday(2).column == .weekday(2))
		#expect(UsageCalendarSelection.month.column == nil)
		#expect(UsageCalendarSelection.week(Date()).column == nil)
		#expect(UsageAnalytics.normalizeDomainFilter("https://www.GitHub.com:443/org/repo?x=1") == "github.com")
		#expect(UsageAnalytics.domain("gist.github.com", matchesFilter: "github.com"))
		#expect(!UsageAnalytics.domain("notgithub.com", matchesFilter: "github.com"))

		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		let now = TestSupport.date("2026-12-19T10:00:00Z")
		let today = try TimeSupport.parseDateRange(date: "today", start: nil, end: nil, now: now, calendar: calendar)
		#expect(today.start == TestSupport.date("2026-12-19T00:00:00Z"))
		#expect(today.end == now)
		let day = try TimeSupport.parseDateRange(date: "2026-12-18", start: nil, end: nil, now: now, calendar: calendar)
		#expect(day.start == TestSupport.date("2026-12-18T00:00:00Z"))
		#expect(day.end == TestSupport.date("2026-12-19T00:00:00Z"))
		#expect(throws: LibreScreenTimeError.self) {
			try TimeSupport.parseDateRange(date: "2026-02-31", start: nil, end: nil, now: now, calendar: calendar)
		}
	}
}
