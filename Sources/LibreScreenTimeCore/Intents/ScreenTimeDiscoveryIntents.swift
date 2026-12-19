import Foundation
import AppIntents

public struct GetDevicesIntent: AppIntent {
	public static let title: LocalizedStringResource = "Get Devices"
	public static let description = IntentDescription("Get the devices available to filter Check Screen Time, Get Screen Time, and Get Screen Time Summary.")
	public static let openAppWhenRun: Bool = false

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<[ScreenTimeDeviceEntity]> & ProvidesDialog {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		let devices = ScreenTimeIntentSupport.deviceEntities(from: suggestions)
		let names = devices.prefix(4).map(\.name).joined(separator: ", ")
		let suffix = devices.count > 4 ? ", ..." : ""
		let dialog: IntentDialog = devices.isEmpty ? "No devices found." : "\(devices.count) devices: \(names)\(suffix)."
		return .result(value: devices, dialog: dialog)
	}
}

public struct GetApplicationsIntent: AppIntent {
	public static let title: LocalizedStringResource = "Get Applications"
	public static let description = IntentDescription("Get the applications available to filter Check Screen Time, Get Screen Time, and Get Screen Time Summary.")
	public static let openAppWhenRun: Bool = false

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<[ScreenTimeAppEntity]> & ProvidesDialog {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		let applications = ScreenTimeIntentSupport.appEntities(from: suggestions)
		let names = applications.prefix(4).map(\.name).joined(separator: ", ")
		let suffix = applications.count > 4 ? ", ..." : ""
		let dialog: IntentDialog = applications.isEmpty ? "No applications found." : "\(applications.count) applications: \(names)\(suffix)."
		return .result(value: applications, dialog: dialog)
	}
}

public struct GetWebsitesIntent: AppIntent {
	public static let title: LocalizedStringResource = "Get Websites"
	public static let description = IntentDescription("Get the websites available to filter Check Screen Time, Get Screen Time, and Get Screen Time Summary.")
	public static let openAppWhenRun: Bool = false

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<[ScreenTimeWebsiteEntity]> & ProvidesDialog {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		let websites = ScreenTimeIntentSupport.websiteEntities(from: suggestions)
		let names = websites.prefix(4).map(\.name).joined(separator: ", ")
		let suffix = websites.count > 4 ? ", ..." : ""
		let dialog: IntentDialog = websites.isEmpty ? "No websites found." : "\(websites.count) websites: \(names)\(suffix)."
		return .result(value: websites, dialog: dialog)
	}
}
