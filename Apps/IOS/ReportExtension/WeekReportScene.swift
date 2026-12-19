import Foundation
@preconcurrency import DeviceActivity
import ExtensionKit
import SwiftUI
import ManagedSettings

struct WeekReportDay: Identifiable, Sendable {
	var id: Date
	var date: Date
	var seconds: Double
}

struct WeekReportConfiguration: Sendable {
	var totalSeconds: Double
	var dailyAverageSeconds: Double
	var days: [WeekReportDay]
	var applications: [ReportRow]
	var websites: [ReportRow]
	var isEmpty: Bool { totalSeconds <= 0 }
}

struct WeekReportScene: @preconcurrency DeviceActivityReportScene {
	let context: DeviceActivityReport.Context = .week
	let content: (WeekReportConfiguration) -> WeekReportView

	init() {
		self.content = { configuration in WeekReportView(configuration: configuration) }
	}

	nonisolated func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> WeekReportConfiguration {
		let calendar = Calendar.current
		var total: Double = 0
		var dailyTotals: [Date: Double] = [:]
		var applicationTotals: [String: Double] = [:]
		var websiteTotals: [String: Double] = [:]
		var dailyInterval: DateInterval?
		for await entry in data {
			if case .daily(let interval) = entry.segmentInterval {
				if let existing = dailyInterval {
					dailyInterval = DateInterval(start: min(existing.start, interval.start), end: max(existing.end, interval.end))
				} else {
					dailyInterval = interval
				}
			}
			for await segment in entry.activitySegments {
				let day = calendar.startOfDay(for: segment.dateInterval.start)
				total += segment.totalActivityDuration
				dailyTotals[day, default: 0] += segment.totalActivityDuration
				for await category in segment.categories {
					for await app in category.applications {
						let name = app.application.localizedDisplayName ?? "Other applications"
						applicationTotals[name, default: 0] += app.totalActivityDuration
					}
					for await web in category.webDomains {
						let name = web.webDomain.domain ?? "Other websites"
						websiteTotals[name, default: 0] += web.totalActivityDuration
					}
				}
			}
		}
		let days = weekDates(for: dailyInterval, observed: dailyTotals, calendar: calendar).map { date in
			WeekReportDay(id: date, date: date, seconds: dailyTotals[date] ?? 0)
		}
		let applications = applicationTotals
			.map { ReportRow(name: $0.key, seconds: $0.value) }
			.sorted { $0.seconds > $1.seconds }
		let websites = websiteTotals
			.map { ReportRow(name: $0.key, seconds: $0.value) }
			.sorted { $0.seconds > $1.seconds }
		return WeekReportConfiguration(
			totalSeconds: total,
			dailyAverageSeconds: total / Double(max(1, days.count)),
			days: days,
			applications: Array(applications.prefix(8)),
			websites: Array(websites.prefix(8))
		)
	}
}

private func weekDates(for interval: DateInterval?, observed: [Date: Double], calendar: Calendar) -> [Date] {
	if let interval {
		var dates: [Date] = []
		var day = calendar.startOfDay(for: interval.start)
		while day < interval.end && dates.count < 366 {
			dates.append(day)
			guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
			day = next
		}
		if !dates.isEmpty {
			return dates
		}
	}
	if !observed.isEmpty {
		return observed.keys.sorted()
	}
	let today = calendar.startOfDay(for: Date())
	return (0..<7).reversed().compactMap { offset in
		calendar.date(byAdding: .day, value: -offset, to: today)
	}
}
