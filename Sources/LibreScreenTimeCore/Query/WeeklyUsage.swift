import Foundation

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
		if startYear == endYear && startMonth == endMonth && startDay == endDay {
			return "\(startDay) \(monthName(startMonth)) \(startYear)"
		}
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
	case weekday(Int)
	case weeks
	case months

	public var selectedDay: Date? {
		if case .day(let date) = self { return date }
		return nil
	}

	public var selectedWeekStart: Date? {
		if case .week(let date) = self { return date }
		return nil
	}

	public var selectedWeekday: Int? {
		if case .weekday(let weekday) = self { return weekday }
		return nil
	}

	public var column: UsageCalendarColumn? {
		switch self {
		case .months: return .months
		case .weeks: return .weeks
		case .weekday(let weekday): return .weekday(weekday)
		case .day, .week, .month: return nil
		}
	}
}

public enum UsageCalendarColumn: Sendable, Equatable, Hashable {
	case months
	case weeks
	case weekday(Int)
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
	public static func columnOrder(selectableWeekdays: [Int]) -> [UsageCalendarColumn] {
		[.months, .weeks] + selectableWeekdays.map(UsageCalendarColumn.weekday)
	}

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

	public static func monthName(startingAt monthStart: Date, calendar: Calendar = .current) -> String {
		let formatter = DateFormatter()
		formatter.calendar = calendar
		formatter.timeZone = calendar.timeZone
		formatter.locale = calendar.locale ?? Locale.current
		formatter.setLocalizedDateFormatFromTemplate("MMMM")
		return formatter.string(from: monthStart)
	}

	public static func weekdayDates(forWeekday weekday: Int, from earliestDay: Date, through latestDay: Date, calendar: Calendar = .current) -> [Date] {
		guard (1...7).contains(weekday) else { return [] }
		let first = calendar.startOfDay(for: earliestDay)
		let last = calendar.startOfDay(for: latestDay)
		guard last >= first else { return [] }
		var dates: [Date] = []
		var cursor = first
		var guardCount = 0
		while cursor <= last && guardCount < 40_000 {
			if calendar.component(.weekday, from: cursor) == weekday { dates.append(cursor) }
			guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
			cursor = calendar.startOfDay(for: next)
			guardCount += 1
		}
		return dates
	}

	public static func weekdayPluralName(forWeekday weekday: Int, calendar: Calendar = .current) -> String {
		let symbols = calendar.weekdaySymbols
		guard weekday >= 1, weekday <= symbols.count else { return "" }
		return symbols[weekday - 1] + "s"
	}

	public static func shortMonthName(startingAt date: Date, calendar: Calendar = .current) -> String {
		let formatter = DateFormatter()
		formatter.calendar = calendar
		formatter.timeZone = calendar.timeZone
		formatter.locale = calendar.locale ?? Locale.current
		let months = formatter.shortMonthSymbols ?? []
		let index = calendar.component(.month, from: date)
		return index >= 1 && index <= months.count ? months[index - 1] : ""
	}

	public static func weekdayDatesLabel(forWeekday weekday: Int, from earliestDay: Date, through latestDay: Date, calendar: Calendar = .current) -> String {
		let dates = weekdayDates(forWeekday: weekday, from: earliestDay, through: latestDay, calendar: calendar)
		guard !dates.isEmpty else { return "" }
		var groups: [(month: Date, days: [Int])] = []
		for date in dates {
			let month = monthStart(for: date, calendar: calendar)
			if let last = groups.indices.last, groups[last].month == month {
				groups[last].days.append(calendar.component(.day, from: date))
			} else {
				groups.append((month, [calendar.component(.day, from: date)]))
			}
		}
		let monthTexts = groups.map { group in
			"\(group.days.map(String.init).joined(separator: ", ")) \(shortMonthName(startingAt: group.month, calendar: calendar))"
		}
		let monthYears = groups.map { calendar.component(.year, from: $0.month) }
		var parts: [String] = []
		for index in monthTexts.indices {
			let isLastInYear = index == monthTexts.count - 1 || monthYears[index + 1] != monthYears[index]
			parts.append(isLastInYear ? "\(monthTexts[index]) \(monthYears[index])" : monthTexts[index])
		}
		return parts.joined(separator: "; ")
	}

	public static func majorityMonth(forWeekday weekday: Int, from earliestDay: Date, through latestDay: Date, calendar: Calendar = .current) -> Date? {
		let dates = weekdayDates(forWeekday: weekday, from: earliestDay, through: latestDay, calendar: calendar)
		guard !dates.isEmpty else { return nil }
		var counts: [Date: Int] = [:]
		for date in dates {
			let month = monthStart(for: date, calendar: calendar)
			counts[month, default: 0] += 1
		}
		return counts.max { lhs, rhs in
			if lhs.value != rhs.value { return lhs.value < rhs.value }
			return lhs.key < rhs.key
		}?.key
	}

	public static func weeksLabel(forWeekStarts weekStarts: [Date], calendar: Calendar = .current) -> String {
		let sorted = weekStarts.sorted()
		guard !sorted.isEmpty else { return "" }
		var groups: [(year: Int, weeks: [Int])] = []
		for weekStart in sorted {
			let year = calendar.component(.yearForWeekOfYear, from: weekStart)
			let week = UsageCalendar.weekNumber(for: weekStart, calendar: calendar)
			if let last = groups.indices.last, groups[last].year == year {
				groups[last].weeks.append(week)
			} else {
				groups.append((year, [week]))
			}
		}
		let parts: [String] = groups.map { group in
			let weeks = group.weeks
			if weeks.count == 1 { return "\(group.year) W\(weeks[0])" }
			if let first = weeks.first, let last = weeks.last, weeks == Array(first...last) {
				return "\(group.year) W\(first) – \(last)"
			}
			return "\(group.year) W\(weeks.map(String.init).joined(separator: ", "))"
		}
		return parts.joined(separator: "; ")
	}

	public static func monthsLabel(forMonthStarts monthStarts: [Date], calendar: Calendar = .current) -> String {
		let sorted = monthStarts.sorted()
		guard let first = sorted.first, let last = sorted.last else { return "" }
		let firstYear = calendar.component(.year, from: first)
		let lastYear = calendar.component(.year, from: last)
		let firstName = shortMonthName(startingAt: first, calendar: calendar)
		let lastName = shortMonthName(startingAt: last, calendar: calendar)
		if sorted.count == 1 || calendar.isDate(first, inSameDayAs: last) { return "\(firstName) \(firstYear)" }
		if firstYear == lastYear { return "\(firstName) – \(lastName) \(firstYear)" }
		return "\(firstName) \(firstYear) – \(lastName) \(lastYear)"
	}

	public static func isAlternateMonth(_ date: Date, relativeTo earliestMonthStart: Date, calendar: Calendar = .current) -> Bool {
		let first = monthStart(for: earliestMonthStart, calendar: calendar)
		let month = monthStart(for: date, calendar: calendar)
		let distance = calendar.dateComponents([.month], from: first, to: month).month ?? 0
		return ((distance % 2) + 2) % 2 == 0
	}

	public static func monthRangeLabel(startingAt monthStart: Date, earliestDay: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
		let startOfMonth = UsageCalendar.monthStart(for: monthStart, calendar: calendar)
		let endOfMonth = UsageCalendar.monthEnd(startingAt: startOfMonth, calendar: calendar)
		let lastDayOfMonth = calendar.date(byAdding: .day, value: -1, to: endOfMonth) ?? endOfMonth
		let today = calendar.startOfDay(for: now)
		let firstAvailable = max(startOfMonth, calendar.startOfDay(for: earliestDay))
		let lastAvailable = min(calendar.startOfDay(for: lastDayOfMonth), today)
		let start = min(firstAvailable, lastAvailable)
		let dayCount = max(1, (calendar.dateComponents([.day], from: start, to: lastAvailable).day ?? 0) + 1)
		return UsageWeekCalendar.rangeLabel(startingAt: start, dayCount: dayCount, calendar: calendar)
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

	public static func timelineMonths(from earliestMonthStart: Date, through latestMonthStart: Date, calendar: Calendar = .current) -> [UsageCalendarTimelineMonth] {
		let first = monthStart(for: min(earliestMonthStart, latestMonthStart), calendar: calendar)
		let last = monthStart(for: max(earliestMonthStart, latestMonthStart), calendar: calendar)
		var months: [UsageCalendarTimelineMonth] = []
		var cursor = first
		var guardCount = 0
		while cursor <= last && guardCount < 2400 {
			let end = monthEnd(startingAt: cursor, calendar: calendar)
			let weekStarts = weeks(forMonthStartingAt: cursor, calendar: calendar).map(\.weekStart)
			months.append(UsageCalendarTimelineMonth(monthStart: cursor, monthEnd: end, weekStarts: weekStarts))
			guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
			cursor = monthStart(for: next, calendar: calendar)
			guardCount += 1
		}
		return months
	}

	public static func timelineWeeks(from earliestMonthStart: Date, through latestMonthStart: Date, calendar: Calendar = .current) -> [UsageCalendarWeekRow] {
		let months = timelineMonths(from: earliestMonthStart, through: latestMonthStart, calendar: calendar)
		let firstMonthStart = months.first?.monthStart ?? monthStart(for: earliestMonthStart, calendar: calendar)
		let lastMonthEnd = months.last?.monthEnd ?? monthEnd(startingAt: latestMonthStart, calendar: calendar)
		var seen = Set<Date>()
		var rows: [UsageCalendarWeekRow] = []
		for month in months {
			let monthWeeks = weeks(forMonthStartingAt: month.monthStart, calendar: calendar)
			for week in monthWeeks where seen.insert(week.weekStart).inserted {
				let days = week.days.map { cell -> UsageCalendarCell in
					let day = calendar.startOfDay(for: cell.date)
					return UsageCalendarCell(date: day, inMonth: day >= firstMonthStart && day < lastMonthEnd)
				}
				rows.append(UsageCalendarWeekRow(weekNumber: week.weekNumber, weekStart: week.weekStart, days: days))
			}
		}
		return rows.sorted { $0.weekStart < $1.weekStart }
	}

	public static func timelineWeeks(startingAt earliestDay: Date, through latestDay: Date, calendar: Calendar = .current) -> [UsageCalendarWeekRow] {
		let firstWeek = UsageWeekCalendar.weekStart(for: min(earliestDay, latestDay), calendar: calendar)
		let lastWeek = UsageWeekCalendar.weekStart(for: max(earliestDay, latestDay), calendar: calendar)
		guard firstWeek <= lastWeek else { return [] }
		var rows: [UsageCalendarWeekRow] = []
		var cursor = firstWeek
		var guardCount = 0
		while cursor <= lastWeek && guardCount < 2400 {
			let days = (0..<7).compactMap { offset -> UsageCalendarCell? in
				guard let raw = calendar.date(byAdding: .day, value: offset, to: cursor) else { return nil }
				return UsageCalendarCell(date: calendar.startOfDay(for: raw), inMonth: true)
			}
			rows.append(UsageCalendarWeekRow(weekNumber: weekNumber(for: cursor, calendar: calendar), weekStart: cursor, days: days))
			guard let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
			cursor = next
			guardCount += 1
		}
		return rows
	}

	public static func ownerMonthStart(for week: UsageCalendarWeekRow, calendar: Calendar = .current) -> Date {
		var counts: [Date: Int] = [:]
		for cell in week.days {
			let month = monthStart(for: cell.date, calendar: calendar)
			counts[month, default: 0] += 1
		}
		let weekMonth = monthStart(for: week.weekStart, calendar: calendar)
		guard let highest = counts.values.max() else { return weekMonth }
		if counts[weekMonth] == highest { return weekMonth }
		return counts.filter { $0.value == highest }.keys.sorted().first ?? weekMonth
	}

	public static func majorityVisibleMonth(
		visibleWeekWeights: [Date: Double],
		weeks: [UsageCalendarWeekRow],
		current: Date? = nil,
		calendar: Calendar = .current
	) -> Date? {
		var totals: [Date: Double] = [:]
		for week in weeks {
			guard let weight = visibleWeekWeights[week.weekStart], weight > 0 else { continue }
			let owner = ownerMonthStart(for: week, calendar: calendar)
			totals[owner, default: 0] += weight
		}
		let currentMonth = current.map { monthStart(for: $0, calendar: calendar) }
		guard !totals.isEmpty else { return currentMonth }
		func ranked(_ lhs: (key: Date, value: Double), _ rhs: (key: Date, value: Double)) -> Bool {
			if lhs.value != rhs.value { return lhs.value > rhs.value }
			return lhs.key < rhs.key
		}
		let currentWeight = currentMonth.flatMap { totals[$0] } ?? 0
		let bestOther = totals.filter { $0.key != currentMonth }.max(by: ranked)
		if let currentMonth, currentWeight > 0, currentWeight >= (bestOther?.value ?? 0) {
			return currentMonth
		}
		if let bestOther { return bestOther.key }
		return currentMonth ?? totals.max(by: ranked)?.key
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

public struct UsageCalendarTimelineMonth: Codable, Sendable, Hashable, Identifiable {
	public var monthStart: Date
	public var monthEnd: Date
	public var weekStarts: [Date]

	public var id: Date { monthStart }

	public init(monthStart: Date, monthEnd: Date, weekStarts: [Date]) {
		self.monthStart = monthStart
		self.monthEnd = monthEnd
		self.weekStarts = weekStarts
	}
}

public struct UsageCalendarMonthBlock: Codable, Sendable, Hashable, Identifiable {
	public var monthStart: Date
	public var weekStarts: [Date]

	public var id: Date { monthStart }

	public init(monthStart: Date, weekStarts: [Date]) {
		self.monthStart = monthStart
		self.weekStarts = weekStarts
	}
}

public struct UsagePeriodAverages: Codable, Sendable, Hashable {
	public var monthlySeconds: Double
	public var weeklySeconds: Double
	public var dailySeconds: Double

	public static let zero = UsagePeriodAverages(monthlySeconds: 0, weeklySeconds: 0, dailySeconds: 0)

	public init(monthlySeconds: Double, weeklySeconds: Double, dailySeconds: Double) {
		self.monthlySeconds = monthlySeconds
		self.weeklySeconds = weeklySeconds
		self.dailySeconds = dailySeconds
	}
}

public struct UsageCalendarTimeline: Codable, Sendable, Hashable {
	public var months: [UsageCalendarTimelineMonth]
	public var weeks: [UsageCalendarWeekRow]
	public var days: [UsageDayBucket]

	public var earliestMonthStart: Date? { months.first?.monthStart }
	public var latestMonthStart: Date? { months.last?.monthStart }

	public var firstUsageDay: Date? {
		days.first { $0.seconds > 0 || !$0.deviceSeconds.isEmpty }?.date
	}

	public init(months: [UsageCalendarTimelineMonth], weeks: [UsageCalendarWeekRow], days: [UsageDayBucket]) {
		self.months = months
		self.weeks = weeks
		self.days = days
	}

	public func month(containing date: Date, calendar: Calendar = .current) -> UsageCalendarTimelineMonth? {
		let target = UsageCalendar.monthStart(for: date, calendar: calendar)
		return months.first { calendar.isDate($0.monthStart, inSameDayAs: target) }
	}

	public func day(for date: Date, calendar: Calendar = .current) -> UsageDayBucket? {
		let target = calendar.startOfDay(for: date)
		return days.first { calendar.isDate($0.date, inSameDayAs: target) }
	}

	public func weeks(forMonthStartingAt monthStart: Date, calendar: Calendar = .current) -> [UsageCalendarWeekRow] {
		guard let month = month(containing: monthStart, calendar: calendar) else { return [] }
		let starts = Set(month.weekStarts)
		return weeks.filter { starts.contains($0.weekStart) }
	}

	public func monthBlocks(calendar: Calendar = .current) -> [UsageCalendarMonthBlock] {
		guard let firstMonth = months.first?.monthStart, let lastMonth = months.last?.monthStart else { return [] }
		var blocks: [UsageCalendarMonthBlock] = []
		var currentMonth: Date?
		var currentWeeks: [Date] = []
		for week in weeks {
			var owner = UsageCalendar.ownerMonthStart(for: week, calendar: calendar)
			if owner < firstMonth { owner = firstMonth }
			if owner > lastMonth { owner = lastMonth }
			if owner == currentMonth {
				currentWeeks.append(week.weekStart)
			} else {
				if let currentMonth {
					blocks.append(UsageCalendarMonthBlock(monthStart: currentMonth, weekStarts: currentWeeks))
				}
				currentMonth = owner
				currentWeeks = [week.weekStart]
			}
		}
		if let currentMonth {
			blocks.append(UsageCalendarMonthBlock(monthStart: currentMonth, weekStarts: currentWeeks))
		}
		return blocks
	}

	public func monthBlock(forMonthStartingAt monthStart: Date, calendar: Calendar = .current) -> UsageCalendarMonthBlock? {
		let target = UsageCalendar.monthStart(for: monthStart, calendar: calendar)
		return monthBlocks(calendar: calendar).first { calendar.isDate($0.monthStart, inSameDayAs: target) }
	}

	public func periodAverages(
		from earliestDay: Date,
		through latestDay: Date,
		selectedDeviceIDs: Set<String>? = nil,
		calendar: Calendar = .current
	) -> UsagePeriodAverages {
		let first = calendar.startOfDay(for: earliestDay)
		let last = calendar.startOfDay(for: latestDay)
		guard last >= first else { return .zero }
		var secondsByDay: [Date: Double] = [:]
		for bucket in days {
			secondsByDay[calendar.startOfDay(for: bucket.date)] = bucket.seconds(for: selectedDeviceIDs)
		}
		var total = 0.0
		var dayCount = 0
		var coveredMonths = 0.0
		var cursor = first
		var guardCount = 0
		while cursor <= last && guardCount < 40_000 {
			total += secondsByDay[cursor] ?? 0
			dayCount += 1
			let monthStart = UsageCalendar.monthStart(for: cursor, calendar: calendar)
			let monthEnd = UsageCalendar.monthEnd(startingAt: monthStart, calendar: calendar)
			let monthDays = max(1, calendar.dateComponents([.day], from: monthStart, to: monthEnd).day ?? 30)
			coveredMonths += 1.0 / Double(monthDays)
			let next = calendar.date(byAdding: .day, value: 1, to: cursor) ?? cursor.addingTimeInterval(86_400)
			cursor = calendar.startOfDay(for: next)
			guardCount += 1
		}
		guard dayCount > 0 else { return .zero }
		let daily = total / Double(dayCount)
		let weekly = daily * 7
		let monthly = coveredMonths > 0 ? total / coveredMonths : 0
		return UsagePeriodAverages(monthlySeconds: monthly, weeklySeconds: weekly, dailySeconds: daily)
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

	public static func calendarTimeline(
		samples: [UsageSample],
		devices: [DeviceInfo],
		query: UsageQuery,
		earliestDay: Date,
		latestDay: Date,
		sources: [SourceStatus] = [],
		notes: [String] = [],
		generatedAt: Date = Date(),
		calendar: Calendar = .current
	) -> UsageCalendarTimeline {
		let firstDay = calendar.startOfDay(for: min(earliestDay, latestDay))
		let lastDay = calendar.startOfDay(for: max(earliestDay, latestDay))
		let months = UsageCalendar.timelineMonths(
			from: UsageCalendar.monthStart(for: firstDay, calendar: calendar),
			through: UsageCalendar.monthStart(for: lastDay, calendar: calendar),
			calendar: calendar
		)
		let weeks = UsageCalendar.timelineWeeks(startingAt: firstDay, through: lastDay, calendar: calendar)
		guard let firstWeek = weeks.first?.weekStart, let lastWeek = weeks.last?.weekStart else {
			return UsageCalendarTimeline(months: months, weeks: [], days: [])
		}
		let calendarStart = firstWeek
		let calendarEnd = UsageWeekCalendar.weekEnd(startingAt: lastWeek, calendar: calendar)
		var bucketQuery = query
		bucketQuery.start = min(calendarStart, query.start)
		bucketQuery.end = max(calendarStart, min(calendarEnd, max(query.end, calendarStart)))
		let days = UsageAnalytics.dayBuckets(
			samples: samples,
			devices: devices,
			query: bucketQuery,
			in: DateInterval(start: calendarStart, end: calendarEnd),
			calendar: calendar
		)
		return UsageCalendarTimeline(months: months, weeks: weeks, days: days)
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
	public static func weekdayReport(
		samples: [UsageSample],
		devices: [DeviceInfo],
		query: UsageQuery,
		weekday: Int,
		earliestDay: Date,
		latestDay: Date,
		sources: [SourceStatus] = [],
		notes: [String] = [],
		generatedAt: Date = Date(),
		calendar: Calendar = .current
	) -> UsageReport {
		let first = calendar.startOfDay(for: earliestDay)
		let dates = UsageCalendar.weekdayDates(forWeekday: weekday, from: first, through: latestDay, calendar: calendar)
		let dateSet = Set(dates)
		var filtered: [UsageSample] = []
		filtered.reserveCapacity(samples.count / 4)
		for sample in samples {
			let startDay = calendar.startOfDay(for: sample.start)
			let endReference = max(sample.start, sample.end.addingTimeInterval(-0.001))
			let endDay = calendar.startOfDay(for: endReference)
			if startDay == endDay {
				guard dateSet.contains(startDay) else { continue }
				let nextDay = calendar.date(byAdding: .day, value: 1, to: startDay) ?? startDay.addingTimeInterval(86_400)
				let dayEnd = min(nextDay, latestDay)
				let overlapStart = max(sample.start, startDay)
				let overlapEnd = min(sample.end, dayEnd)
				guard overlapEnd > overlapStart else { continue }
				if sample.start >= overlapStart && sample.end <= overlapEnd {
					filtered.append(sample)
				} else {
					var piece = sample
					piece.start = overlapStart
					piece.end = overlapEnd
					filtered.append(piece)
				}
			} else {
				for day in dates where day <= sample.end && day.addingTimeInterval(86_400) > sample.start {
					let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
					let dayEnd = min(nextDay, latestDay)
					let overlapStart = max(sample.start, day)
					let overlapEnd = min(sample.end, dayEnd)
					guard overlapEnd > overlapStart else { continue }
					var piece = sample
					piece.start = overlapStart
					piece.end = overlapEnd
					filtered.append(piece)
				}
			}
		}
		var reportQuery = query
		reportQuery.start = first
		reportQuery.end = max(first, latestDay)
		return UsageAnalytics.report(samples: filtered, devices: devices, query: reportQuery, sources: sources, notes: notes, generatedAt: generatedAt)
	}
}
