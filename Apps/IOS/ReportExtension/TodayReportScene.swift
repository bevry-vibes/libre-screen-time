import Foundation
@preconcurrency import DeviceActivity
import ExtensionKit
import SwiftUI
import ManagedSettings

struct ReportRow: Identifiable, Sendable {
	var id: String { name }
	var name: String
	var seconds: Double
}

struct TodayReportConfiguration: Sendable {
	var totalSeconds: Double
	var deviceName: String?
	var lastUpdated: Date?
	var applications: [ReportRow]
	var websites: [ReportRow]
	var isEmpty: Bool { totalSeconds <= 0 }
}

struct TodayReportScene: @preconcurrency DeviceActivityReportScene {
	let context: DeviceActivityReport.Context = .today
	let content: (TodayReportConfiguration) -> TodayReportView

	init() {
		self.content = { configuration in TodayReportView(configuration: configuration) }
	}

	nonisolated func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> TodayReportConfiguration {
		var total: Double = 0
		var applicationTotals: [String: Double] = [:]
		var websiteTotals: [String: Double] = [:]
		var deviceName: String?
		var lastUpdated: Date?
		for await entry in data {
			if deviceName == nil { deviceName = entry.device.name }
			if lastUpdated == nil || entry.lastUpdatedDate > lastUpdated! { lastUpdated = entry.lastUpdatedDate }
			for await segment in entry.activitySegments {
				total += segment.totalActivityDuration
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
		let apps = applicationTotals.map { ReportRow(name: $0.key, seconds: $0.value) }.sorted { $0.seconds > $1.seconds }
		let sites = websiteTotals.map { ReportRow(name: $0.key, seconds: $0.value) }.sorted { $0.seconds > $1.seconds }
		return TodayReportConfiguration(totalSeconds: total, deviceName: deviceName, lastUpdated: lastUpdated, applications: Array(apps.prefix(8)), websites: Array(sites.prefix(8)))
	}
}
