import Foundation
import AppIntents

public struct RefreshScreenTimeSyncIntent: AppIntent {
	public static let title: LocalizedStringResource = "Refresh Screen Time Sync"
	public static let description = IntentDescription("Refresh synced Screen Time data. On iPhone, pull the latest encrypted snapshot from paired Macs on the local network. On Mac, refresh the local snapshot.")
	public static let openAppWhenRun: Bool = false

	public init() {}

	public func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
		let result: SyncRefreshResult
		do {
			result = try await LibreScreenTimeRuntime.shared.current.refreshSync()
		} catch {
			throw ScreenTimeIntentError(error.localizedDescription)
		}
		let dialog = IntentDialog("\(result.message)")
		return .result(value: result.message, dialog: dialog)
	}
}
