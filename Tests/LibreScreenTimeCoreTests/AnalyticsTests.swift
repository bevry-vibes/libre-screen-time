import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct AnalyticsTests {
	let devices = [
		DeviceInfo(id: DeviceInfo.localID, name: "Test Mac", model: "Mac", platform: "macOS", isLocal: true),
		DeviceInfo(id: "phone-1", name: "Test iPhone", model: "iPhone", platform: "iOS", isLocal: false),
	]

	@Test func clipsSamplesAcrossMidnight() {
		let samples = [
			TestSupport.sample(id: "com.example.a", start: "2026-12-18T23:30:00Z", end: "2026-12-19T00:30:00Z"),
		]
		let query = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"))
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query)
		#expect(abs(report.totalSeconds - 1800) < 0.001)
		#expect(report.applications.first?.identifier == "com.example.a")
	}

	@Test func totalCountsApplicationsOnlyByDefault() {
		let samples = [
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z", browserID: nil),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", browserID: "com.apple.Safari"),
		]
		let query = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"))
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query)
		#expect(abs(report.totalSeconds - 3600) < 0.001)
		#expect(report.websites.first?.identifier == "github.com")
		#expect(abs((report.websites.first?.seconds ?? 0) - 1800) < 0.001)
	}

	@Test func filtersByApplicationNameOrBundleID() {
		let samples = [
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
			TestSupport.sample(id: "com.example.other", name: "Other", start: "2026-12-19T10:00:00Z", end: "2026-12-19T11:00:00Z"),
		]
		let byName = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"), applications: ["safari"])
		#expect(abs(UsageAnalytics.report(samples: samples, devices: devices, query: byName).totalSeconds - 3600) < 0.001)
		let byID = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"), applications: ["com.example.other"])
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: byID)
		#expect(abs(report.totalSeconds - 3600) < 0.001)
		#expect(report.applications.count == 1)
		#expect(report.applications.first?.name == "Other")
	}

	@Test func filtersWebsitesByDomainSuffixAndURL() {
		let samples = [
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:10:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(.website, id: "gist.github.com", start: "2026-12-19T09:10:00Z", end: "2026-12-19T09:20:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(.website, id: "example.com", start: "2026-12-19T09:20:00Z", end: "2026-12-19T09:40:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
		]
		let query = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"), websites: ["https://www.github.com/org/repo"])
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query)
		#expect(abs(report.totalSeconds - 1200) < 0.001)
		#expect(report.applications.isEmpty)
		#expect(report.websites.map(\.identifier) == ["gist.github.com", "github.com"])
	}

	@Test func combinedFiltersDoNotDoubleCountSelectedBrowser() {
		let samples = [
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(.website, id: "example.com", start: "2026-12-19T09:30:00Z", end: "2026-12-19T09:45:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:45:00Z", end: "2026-12-19T09:50:00Z", browserID: "com.example.otherbrowser"),
		]
		let query = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z"), applications: ["com.apple.Safari"], websites: ["github.com"])
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query)
		#expect(abs(report.totalSeconds - 3900) < 0.001)
		#expect(report.websites.map(\.identifier) == ["github.com"])
		#expect(abs((report.websites.first?.seconds ?? 0) - 300) < 0.001)
	}

	@Test func deviceFilterAndSyncedToggle() {
		let samples = [
			TestSupport.sample(id: "com.example.mac", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
			TestSupport.sample(id: "com.example.phone", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", device: "phone-1", deviceName: "Test iPhone"),
		]
		let start = TestSupport.date("2026-12-19T00:00:00Z")
		let end = TestSupport.date("2026-12-20T00:00:00Z")
		let all = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end))
		#expect(abs(all.totalSeconds - 5400) < 0.001)
		let localOnly = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, includeSyncedDevices: false))
		#expect(abs(localOnly.totalSeconds - 3600) < 0.001)
		let phone = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, deviceIDs: ["Test iPhone"]))
		#expect(abs(phone.totalSeconds - 1800) < 0.001)
		#expect(phone.devices.count == 1)
		#expect(phone.devices.first?.deviceID == "phone-1")
		let unused = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, deviceIDs: ["phone-1", "local"], applications: ["nothing"]))
		#expect(unused.totalSeconds == 0)
		#expect(unused.devices.count == 2)
	}

	@Test func perDeviceBreakdownOnUsageItems() {
		let samples = [
			TestSupport.sample(id: "com.example.shared", name: "Shared", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
			TestSupport.sample(id: "com.example.shared", name: "Shared", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", device: "phone-1", deviceName: "Test iPhone"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:20:00Z", browserID: "com.apple.Safari"),
			TestSupport.sample(.website, id: "github.com", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:10:00Z", device: "phone-1", deviceName: "Test iPhone", browserID: "com.apple.Safari"),
		]
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-20T00:00:00Z")))
		let app = report.applications.first
		#expect(abs((app?.seconds ?? 0) - 5400) < 0.001)
		#expect(abs((app?.deviceSeconds["local"] ?? 0) - 3600) < 0.001)
		#expect(abs((app?.deviceSeconds["phone-1"] ?? 0) - 1800) < 0.001)
		let web = report.websites.first
		#expect(abs((web?.seconds ?? 0) - 1800) < 0.001)
		#expect(abs((web?.deviceSeconds["local"] ?? 0) - 1200) < 0.001)
		#expect(abs((web?.deviceSeconds["phone-1"] ?? 0) - 600) < 0.001)
	}

	@Test func crossPlatformSafariMergesByCanonicalIdentifier() {
		let samples = [
			TestSupport.sample(id: "com.apple.Safari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
			TestSupport.sample(id: "com.apple.mobilesafari", name: "Safari", start: "2026-12-19T09:00:00Z", end: "2026-12-19T09:30:00Z", device: "phone-1", deviceName: "Test iPhone"),
		]
		let start = TestSupport.date("2026-12-19T00:00:00Z")
		let end = TestSupport.date("2026-12-20T00:00:00Z")
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end))
		#expect(report.applications.count == 1)
		let safari = report.applications.first
		#expect(safari?.identifier == "com.apple.Safari")
		#expect(safari?.name == "Safari")
		#expect(abs((safari?.seconds ?? 0) - 5400) < 0.001)
		#expect(abs((safari?.deviceSeconds["local"] ?? 0) - 3600) < 0.001)
		#expect(abs((safari?.deviceSeconds["phone-1"] ?? 0) - 1800) < 0.001)
		let filtered = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, applications: ["com.apple.Safari"]))
		#expect(abs(filtered.totalSeconds - 5400) < 0.001)
		#expect(filtered.applications.count == 1)
	}

	@Test func thresholdIsStrictlyGreaterThan() {
		let samples = [
			TestSupport.sample(id: "com.example.a", start: "2026-12-19T09:00:00Z", end: "2026-12-19T10:00:00Z"),
		]
		let start = TestSupport.date("2026-12-19T00:00:00Z")
		let end = TestSupport.date("2026-12-20T00:00:00Z")
		let equal = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, thresholdSeconds: 3600))
		#expect(equal.threshold?.exceeded == false)
		let lower = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, thresholdSeconds: 3599))
		#expect(lower.threshold?.exceeded == true)
		let higher = UsageAnalytics.report(samples: samples, devices: devices, query: UsageQuery(start: start, end: end, thresholdSeconds: 3601))
		#expect(higher.threshold?.exceeded == false)
		#expect(higher.threshold?.certainty == "exact")
	}

	@Test func intentQueryUsesMultipleDevicesAndEntityConversion() {
		let deviceEntities = [
			ScreenTimeDeviceEntity(id: "local", name: "This Mac", platform: "macOS"),
			ScreenTimeDeviceEntity(id: "phone-1", name: "Test iPhone", platform: "iOS"),
		]
		let appEntities = [ScreenTimeAppEntity(id: "com.apple.Safari", name: "Safari")]
		let webEntities = [ScreenTimeWebsiteEntity(id: "github.com", name: "github.com")]
		let query = ScreenTimeIntentSupport.todayQuery(devices: deviceEntities, applications: appEntities, websites: webEntities, includeSyncedDevices: true, now: TestSupport.date("2026-12-19T10:00:00Z"))
		#expect(query.deviceIDs == ["local", "phone-1"])
		#expect(query.applications == ["com.apple.Safari"])
		#expect(query.websites == ["github.com"])
		let suggestions = UsageSuggestions(
			devices: [UsageSuggestion(id: "local", name: "This Mac", detail: "macOS")],
			applications: [UsageSuggestion(id: "b", name: "Zeta"), UsageSuggestion(id: "a", name: "Alpha")],
			websites: [UsageSuggestion(id: "z.com", name: "z.com"), UsageSuggestion(id: "a.com", name: "a.com")]
		)
		#expect(ScreenTimeIntentSupport.deviceEntities(from: suggestions).map(\.id) == ["local"])
		#expect(ScreenTimeIntentSupport.appEntities(from: suggestions).map(\.name) == ["Alpha", "Zeta"])
		#expect(ScreenTimeIntentSupport.websiteEntities(from: suggestions).map(\.id) == ["a.com", "z.com"])
	}

	@Test func estimatesAreMarked() {
		let samples = [
			TestSupport.sample(id: "all", name: "All applications", start: "2026-12-19T00:00:00Z", end: "2026-12-19T03:00:00Z", isEstimate: true),
		]
		let query = UsageQuery(start: TestSupport.date("2026-12-19T00:00:00Z"), end: TestSupport.date("2026-12-19T12:00:00Z"), thresholdSeconds: 3600)
		let report = UsageAnalytics.report(samples: samples, devices: devices, query: query)
		#expect(report.totalIsEstimate)
		#expect(report.certainty == "estimate")
		#expect(report.threshold?.exceeded == true)
		#expect(report.threshold?.certainty == "estimate")
	}
}
