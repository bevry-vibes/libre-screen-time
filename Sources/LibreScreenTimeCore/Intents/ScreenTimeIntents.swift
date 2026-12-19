import Foundation
import AppIntents

public struct ScreenTimeIntentError: LocalizedError, CustomLocalizedStringResourceConvertible, Sendable {
	public let message: String
	public init(_ message: String) { self.message = message }
	public var errorDescription: String? { message }
	public var localizedStringResource: LocalizedStringResource { "\(message)" }
}

public enum ScreenTimeIntentSupport {
	public static func todayQuery(devices: [ScreenTimeDeviceEntity]?, applications: [ScreenTimeAppEntity]?, websites: [ScreenTimeWebsiteEntity]?, includeSyncedDevices: Bool, thresholdSeconds: Double? = nil, now: Date = Date()) -> UsageQuery {
		let start = Calendar.current.startOfDay(for: now)
		return UsageQuery(
			start: start,
			end: max(now, start),
			deviceIDs: devices?.map(\.id) ?? [],
			applications: applications?.map(\.id) ?? [],
			websites: websites?.map(\.id) ?? [],
			includeSyncedDevices: includeSyncedDevices,
			thresholdSeconds: thresholdSeconds
		)
	}

	public static func seconds(from duration: Duration) -> Double {
		let components = duration.components
		return Double(components.seconds) + Double(components.attoseconds) / 1e18
	}

	public static func deviceEntities(from suggestions: UsageSuggestions) -> [ScreenTimeDeviceEntity] {
		suggestions.devices.map { ScreenTimeDeviceEntity(id: $0.id, name: $0.name, platform: $0.detail) }
	}

	public static func appEntities(from suggestions: UsageSuggestions) -> [ScreenTimeAppEntity] {
		suggestions.applications.map { ScreenTimeAppEntity(id: $0.id, name: $0.name) }
			.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	public static func websiteEntities(from suggestions: UsageSuggestions) -> [ScreenTimeWebsiteEntity] {
		suggestions.websites.map { ScreenTimeWebsiteEntity(id: $0.id, name: $0.name) }
			.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}
}

public struct CheckScreenTimeIntent: AppIntent {
	public static let title: LocalizedStringResource = "Check Screen Time"
	public static let description = IntentDescription("Check whether Screen Time today is more than a time limit, with optional filters for device, application, and website.")
	public static let openAppWhenRun: Bool = false

	@Parameter(title: "Time Limit", description: "The time limit to compare today's Screen Time against.", default: Duration.seconds(7200), defaultUnit: .minutes)
	public var threshold: Duration

	@Parameter(title: "Devices", description: "Limit the check to selected devices. Leave empty to include all devices.")
	public var devices: [ScreenTimeDeviceEntity]?

	@Parameter(title: "Applications", description: "Limit the check to selected applications. Leave empty for all applications.")
	public var applications: [ScreenTimeAppEntity]?

	@Parameter(title: "Websites", description: "Limit the check to selected websites. Leave empty for all websites of the device.")
	public var websites: [ScreenTimeWebsiteEntity]?

	@Parameter(title: "Include Synced Devices", description: "Include usage synced from other devices on the same Apple Account.", default: true)
	public var includeSyncedDevices: Bool

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
		let thresholdSeconds = ScreenTimeIntentSupport.seconds(from: threshold)
		let query = ScreenTimeIntentSupport.todayQuery(devices: devices, applications: applications, websites: websites, includeSyncedDevices: includeSyncedDevices, thresholdSeconds: thresholdSeconds)
		let report: UsageReport
		do {
			report = try await LibreScreenTimeRuntime.shared.current.report(for: query)
		} catch {
			throw ScreenTimeIntentError(error.localizedDescription)
		}
		guard let evaluation = report.threshold else {
			throw ScreenTimeIntentError("Screen Time did not return a threshold result.")
		}
		let totalText = TimeSupport.formatDuration(evaluation.totalSeconds) + (evaluation.certainty == "estimate" ? " (estimate)" : "")
		let limitText = TimeSupport.formatDuration(evaluation.thresholdSeconds)
		let dialog: IntentDialog
		if evaluation.exceeded {
			dialog = "Yes. Screen time is \(totalText), more than \(limitText)."
		} else {
			dialog = "No. Screen time is \(totalText), not more than \(limitText)."
		}
		return .result(value: evaluation.exceeded, dialog: dialog)
	}
}

public struct GetScreenTimeIntent: AppIntent {
	public static let title: LocalizedStringResource = "Get Screen Time"
	public static let description = IntentDescription("Get total Screen Time today in minutes, with optional filters for device, application, and website.")
	public static let openAppWhenRun: Bool = false

	@Parameter(title: "Devices", description: "Limit the result to selected devices. Leave empty to include all devices.")
	public var devices: [ScreenTimeDeviceEntity]?

	@Parameter(title: "Applications", description: "Limit the result to selected applications. Leave empty for all applications.")
	public var applications: [ScreenTimeAppEntity]?

	@Parameter(title: "Websites", description: "Limit the result to selected websites. Leave empty to use applications and websites without a content filter.")
	public var websites: [ScreenTimeWebsiteEntity]?

	@Parameter(title: "Include Synced Devices", description: "Include usage synced from other devices on the same Apple Account.", default: true)
	public var includeSyncedDevices: Bool

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
		let query = ScreenTimeIntentSupport.todayQuery(devices: devices, applications: applications, websites: websites, includeSyncedDevices: includeSyncedDevices)
		let report: UsageReport
		do {
			report = try await LibreScreenTimeRuntime.shared.current.report(for: query)
		} catch {
			throw ScreenTimeIntentError(error.localizedDescription)
		}
		let minutes = Int((report.totalSeconds / 60).rounded())
		let totalText = TimeSupport.formatDuration(report.totalSeconds) + (report.totalIsEstimate ? " (estimate)" : "")
		let dialog: IntentDialog = "Screen time is \(totalText) today."
		return .result(value: minutes, dialog: dialog)
	}
}

public struct GetScreenTimeSummaryIntent: AppIntent {
	public static let title: LocalizedStringResource = "Get Screen Time Summary"
	public static let description = IntentDescription("Get a readable summary of Screen Time today, with optional filters for device, application, and website.")
	public static let openAppWhenRun: Bool = false

	@Parameter(title: "Devices", description: "Limit the summary to selected devices. Leave empty to include all devices.")
	public var devices: [ScreenTimeDeviceEntity]?

	@Parameter(title: "Applications", description: "Limit the summary to selected applications. Leave empty for all applications.")
	public var applications: [ScreenTimeAppEntity]?

	@Parameter(title: "Websites", description: "Limit the summary to selected websites. Leave empty for all websites of the device.")
	public var websites: [ScreenTimeWebsiteEntity]?

	@Parameter(title: "Include Synced Devices", description: "Include usage synced from other devices on the same Apple Account.", default: true)
	public var includeSyncedDevices: Bool

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
		let query = ScreenTimeIntentSupport.todayQuery(devices: devices, applications: applications, websites: websites, includeSyncedDevices: includeSyncedDevices)
		let report: UsageReport
		do {
			report = try await LibreScreenTimeRuntime.shared.current.report(for: query)
		} catch {
			throw ScreenTimeIntentError(error.localizedDescription)
		}
		let summary = TextFormat.summary(report, title: "Screen Time — today")
		let dialog: IntentDialog = "Screen time is \(TimeSupport.formatDuration(report.totalSeconds)) today."
		return .result(value: summary, dialog: dialog)
	}
}

public struct LibreScreenTimeIntentsPackage: AppIntentsPackage {
	public static var includedPackages: [any AppIntentsPackage.Type] { [] }
	public init() {}
}
