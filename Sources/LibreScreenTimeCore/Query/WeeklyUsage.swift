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
		let end = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
		let startYear = calendar.component(.year, from: weekStart)
		let endYear = calendar.component(.year, from: end)
		let startMonth = calendar.component(.month, from: weekStart)
		let endMonth = calendar.component(.month, from: end)
		let formatter = DateFormatter()
		formatter.locale = calendar.locale ?? Locale.current
		let months = formatter.shortMonthSymbols ?? []
		func monthName(_ month: Int) -> String {
			guard month >= 1 && month <= months.count else { return "" }
			return months[month - 1]
		}
		let startDay = calendar.component(.day, from: weekStart)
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
		var days: [UsageDayBucket] = []
		for offset in 0..<7 {
			guard let dayStart = calendar.date(byAdding: .day, value: offset, to: weekStart),
				let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { continue }
			let clipStart = max(dayStart, query.start)
			let clipEnd = min(nextDay, query.end)
			guard clipStart < clipEnd else {
				days.append(UsageDayBucket(date: dayStart, seconds: 0))
				continue
			}
			let dayQuery = UsageQuery(
				start: clipStart,
				end: clipEnd,
				deviceIDs: query.deviceIDs,
				applications: query.applications,
				websites: query.websites,
				includeSyncedDevices: query.includeSyncedDevices
			)
			let dayReport = UsageAnalytics.report(samples: samples, devices: devices, query: dayQuery, generatedAt: generatedAt)
			let deviceSeconds = Dictionary(uniqueKeysWithValues: dayReport.devices.map { ($0.deviceID, $0.seconds) })
			days.append(UsageDayBucket(date: dayStart, seconds: dayReport.totalSeconds, isEstimate: dayReport.totalIsEstimate, deviceSeconds: deviceSeconds))
		}
		return UsageWeekReport(weekStart: weekStart, weekEnd: weekEnd, days: days, report: report)
	}
}
