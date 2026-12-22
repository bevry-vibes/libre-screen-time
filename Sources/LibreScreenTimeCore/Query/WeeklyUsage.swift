import Foundation

public enum UsagePeriod: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
	case day
	case week

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .day: return "Day"
		case .week: return "Week"
		}
	}
}

public enum UsageWeekCalendar {
	public static func weekStart(for date: Date, calendar: Calendar = .current) -> Date {
		calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
	}

	public static func weekEnd(startingAt weekStart: Date, calendar: Calendar = .current) -> Date {
		calendar.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart.addingTimeInterval(7 * 86_400)
	}

	public static func dates(startingAt weekStart: Date, calendar: Calendar = .current) -> [Date] {
		(0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
	}

	public static func rangeLabel(startingAt weekStart: Date, calendar: Calendar = .current) -> String {
		rangeLabel(startingAt: weekStart, dayCount: 7, calendar: calendar)
	}

	public static func rangeLabel(startingAt start: Date, dayCount: Int, calendar: Calendar = .current) -> String {
		let count = max(1, dayCount)
		let end = calendar.date(byAdding: .day, value: count - 1, to: start) ?? start
		let startYear = calendar.component(.year, from: start)
		let endYear = calendar.component(.year, from: end)
		let startMonth = calendar.component(.month, from: start)
		let endMonth = calendar.component(.month, from: end)
		let formatter = DateFormatter()
		formatter.locale = calendar.locale ?? Locale.current
		let months = formatter.shortMonthSymbols ?? []
		func monthName(_ month: Int) -> String {
			guard month >= 1 && month <= months.count else { return "" }
			return months[month - 1]
		}
		let startDay = calendar.component(.day, from: start)
		let endDay = calendar.component(.day, from: end)
		if startYear == endYear && startMonth == endMonth {
			return "\(startDay) – \(endDay) \(monthName(startMonth)) \(startYear)"
		}
		if startYear == endYear {
			return "\(startDay) \(monthName(startMonth)) – \(endDay) \(monthName(endMonth)) \(startYear)"
		}
		return "\(startDay) \(monthName(startMonth)) \(startYear) – \(endDay) \(monthName(endMonth)) \(endYear)"
	}

	public static func averageDivisor(weekStart: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
		let end = weekEnd(startingAt: weekStart, calendar: calendar)
		if now >= end { return 7 }
		if now <= weekStart { return 1 }
		let today = calendar.startOfDay(for: now)
		let elapsed = calendar.dateComponents([.day], from: weekStart, to: today).day ?? 0
		return min(7, max(1, elapsed + 1))
	}
}

public enum UsageCalendarSelection: Sendable, Equatable, Hashable {
	case day(Date)
	case week(Date)
	case month

	public var selectedDay: Date? {
		if case .day(let date) = self { return date }
		return nil
	}

	public var selectedWeekStart: Date? {
		if case .week(let date) = self { return date }
		return nil
	}
}

public struct UsageCalendarCell: Codable, Sendable, Hashable, Identifiable {
	public var date: Date
	public var inMonth: Bool

	public var id: Date { date }

	public init(date: Date, inMonth: Bool) {
		self.date = date
		self.inMonth = inMonth
	}
}

public struct UsageCalendarWeekRow: Codable, Sendable, Hashable, Identifiable {
	public var weekNumber: Int
	public var weekStart: Date
	public var days: [UsageCalendarCell]

	public var id: Date { weekStart }

	public init(weekNumber: Int, weekStart: Date, days: [UsageCalendarCell]) {
		self.weekNumber = weekNumber
		self.weekStart = weekStart
		self.days = days
	}
}

public enum UsageCalendar {
	public static func monthStart(for date: Date, calendar: Calendar = .current) -> Date {
		calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
	}

	public static func monthEnd(startingAt monthStart: Date, calendar: Calendar = .current) -> Date {
		calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart.addingTimeInterval(30 * 86_400)
	}

	public static func monthLabel(startingAt monthStart: Date, calendar: Calendar = .current) -> String {
		let formatter = DateFormatter()
		formatter.calendar = calendar
		formatter.timeZone = calendar.timeZone
		formatter.locale = calendar.locale ?? Locale.current
		formatter.setLocalizedDateFormatFromTemplate("MMMM y")
		return formatter.string(from: monthStart)
	}

	public static func daysInMonth(startingAt monthStart: Date, calendar: Calendar = .current) -> [Date] {
		let end = monthEnd(startingAt: monthStart, calendar: calendar)
		var days: [Date] = []
		var cursor = calendar.startOfDay(for: monthStart)
		var guardCount = 0
		while cursor < end && guardCount < 32 {
			days.append(cursor)
			guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
			cursor = next
			guardCount += 1
		}
		return days
	}

	public static func weekNumber(for weekStart: Date, calendar: Calendar = .current) -> Int {
		calendar.component(.weekOfYear, from: weekStart)
	}

	public static func weeks(forMonthStartingAt monthStart: Date, calendar: Calendar = .current) -> [UsageCalendarWeekRow] {
		let end = monthEnd(startingAt: monthStart, calendar: calendar)
		var weekStart = UsageWeekCalendar.weekStart(for: monthStart, calendar: calendar)
		var rows: [UsageCalendarWeekRow] = []
		while weekStart < end && rows.count < 6 {
			let days = (0..<7).compactMap { offset -> UsageCalendarCell? in
				guard let rawDate = calendar.date(byAdding: .day, value: offset, to: weekStart) else { return nil }
				let date = calendar.startOfDay(for: rawDate)
				return UsageCalendarCell(date: date, inMonth: date >= monthStart && date < end)
			}
			rows.append(UsageCalendarWeekRow(weekNumber: weekNumber(for: weekStart, calendar: calendar), weekStart: weekStart, days: days))
			guard let next = calendar.date(byAdding: .day, value: 7, to: weekStart) else { break }
			weekStart = next
		}
		return rows
	}

	public static func elapsedDayCount(monthStart: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
		let days = daysInMonth(startingAt: monthStart, calendar: calendar).count
		guard days > 0 else { return 1 }
		let end = monthEnd(startingAt: monthStart, calendar: calendar)
		if now >= end { return days }
		if now <= monthStart { return 1 }
		let today = calendar.startOfDay(for: now)
		let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: monthStart), to: today).day ?? 0
		return min(days, max(1, elapsed + 1))
	}
}

public struct UsageDayBucket: Codable, Sendable, Hashable, Identifiable {
	public var date: Date
	public var seconds: Double
	public var isEstimate: Bool
	public var deviceSeconds: [String: Double]

	public var id: Date { date }

	public init(date: Date, seconds: Double, isEstimate: Bool = false, deviceSeconds: [String: Double] = [:]) {
		self.date = date
		self.seconds = seconds
		self.isEstimate = isEstimate
		self.deviceSeconds = deviceSeconds
	}

	public func seconds(for deviceIDs: Set<String>?) -> Double {
		guard let deviceIDs else { return seconds }
		return deviceIDs.reduce(0) { $0 + (deviceSeconds[$1] ?? 0) }
	}
}

public struct UsageWeekReport: Codable, Sendable, Hashable {
	public var weekStart: Date
	public var weekEnd: Date
	public var days: [UsageDayBucket]
	public var report: UsageReport

	public init(weekStart: Date, weekEnd: Date, days: [UsageDayBucket], report: UsageReport) {
		self.weekStart = weekStart
		self.weekEnd = weekEnd
		self.days = days
		self.report = report
	}

	public func totalSeconds(selectedDeviceIDs: Set<String>? = nil) -> Double {
		days.reduce(0) { $0 + $1.seconds(for: selectedDeviceIDs) }
	}

	public func averageSeconds(selectedDeviceIDs: Set<String>? = nil, now: Date = Date(), calendar: Calendar = .current) -> Double {
		let divisor = max(1, UsageWeekCalendar.averageDivisor(weekStart: weekStart, now: now, calendar: calendar))
		return totalSeconds(selectedDeviceIDs: selectedDeviceIDs) / Double(divisor)
	}
}

public struct UsageMonthReport: Codable, Sendable, Hashable {
	public var monthStart: Date
	public var monthEnd: Date
	public var weeks: [UsageCalendarWeekRow]
	public var days: [UsageDayBucket]
	public var calendarDays: [UsageDayBucket]
	public var report: UsageReport

	public init(monthStart: Date, monthEnd: Date, weeks: [UsageCalendarWeekRow], days: [UsageDayBucket], calendarDays: [UsageDayBucket]? = nil, report: UsageReport) {
		self.monthStart = monthStart
		self.monthEnd = monthEnd
		self.weeks = weeks
		self.days = days
		self.calendarDays = calendarDays ?? days
		self.report = report
	}

	public func bucket(for date: Date, calendar: Calendar = .current) -> UsageDayBucket? {
		let day = calendar.startOfDay(for: date)
		return days.first { calendar.isDate($0.date, inSameDayAs: day) }
	}

	public func totalSeconds(selectedDeviceIDs: Set<String>? = nil) -> Double {
		days.reduce(0) { $0 + $1.seconds(for: selectedDeviceIDs) }
	}

	public func averageSeconds(selectedDeviceIDs: Set<String>? = nil, now: Date = Date(), calendar: Calendar = .current) -> Double {
		let divisor = UsageCalendar.elapsedDayCount(monthStart: monthStart, now: now, calendar: calendar)
		return totalSeconds(selectedDeviceIDs: selectedDeviceIDs) / Double(max(1, divisor))
	}
}

extension UsageAnalytics {
	public static func weekReport(
		samples: [UsageSample],
		devices: [DeviceInfo],
		query: UsageQuery,
		weekStart: Date,
		sources: [SourceStatus] = [],
		notes: [String] = [],
		generatedAt: Date = Date(),
		calendar: Calendar = .current
	) -> UsageWeekReport {
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: weekStart, calendar: calendar)
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query, sources: sources, notes: notes, generatedAt: generatedAt)
		let buckets = UsageAnalytics.dayBuckets(samples: samples, devices: devices, query: query, in: DateInterval(start: weekStart, end: weekEnd), calendar: calendar)
		let bucketMap = Dictionary(uniqueKeysWithValues: buckets.map { ($0.date, $0) })
		let days: [UsageDayBucket] = (0..<7).map { offset in
			let dayStart = calendar.date(byAdding: .day, value: offset, to: weekStart).map { calendar.startOfDay(for: $0) } ?? weekStart
			return bucketMap[dayStart] ?? UsageDayBucket(date: dayStart, seconds: 0)
		}
		return UsageWeekReport(weekStart: weekStart, weekEnd: weekEnd, days: days, report: report)
	}

	public static func monthReport(
		samples: [UsageSample],
		devices: [DeviceInfo],
		query: UsageQuery,
		monthStart: Date,
		sources: [SourceStatus] = [],
		notes: [String] = [],
		generatedAt: Date = Date(),
		calendar: Calendar = .current
	) -> UsageMonthReport {
		let monthEnd = UsageCalendar.monthEnd(startingAt: monthStart, calendar: calendar)
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query, sources: sources, notes: notes, generatedAt: generatedAt)
		let weeks = UsageCalendar.weeks(forMonthStartingAt: monthStart, calendar: calendar)
		let calendarStart = weeks.first?.weekStart ?? monthStart
		let calendarEnd = UsageWeekCalendar.weekEnd(startingAt: weeks.last?.weekStart ?? monthStart, calendar: calendar)
		var bucketQuery = query
		bucketQuery.start = calendarStart
		bucketQuery.end = max(calendarEnd, query.end)
		let buckets = UsageAnalytics.dayBuckets(samples: samples, devices: devices, query: bucketQuery, in: DateInterval(start: calendarStart, end: calendarEnd), calendar: calendar)
		let bucketMap = Dictionary(uniqueKeysWithValues: buckets.map { ($0.date, $0) })
		var calendarDays: [UsageDayBucket] = []
		for week in weeks {
			for cell in week.days {
				let day = calendar.startOfDay(for: cell.date)
				if let last = calendarDays.last, calendar.isDate(last.date, inSameDayAs: day) { continue }
				calendarDays.append(bucketMap[day] ?? UsageDayBucket(date: day, seconds: 0))
			}
		}
		let days = UsageCalendar.daysInMonth(startingAt: monthStart, calendar: calendar).map { day in
			bucketMap[day] ?? UsageDayBucket(date: day, seconds: 0)
		}
		return UsageMonthReport(monthStart: monthStart, monthEnd: monthEnd, weeks: weeks, days: days, calendarDays: calendarDays, report: report)
	}
}
