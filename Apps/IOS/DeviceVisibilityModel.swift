import Foundation
import SwiftUI
import LibreScreenTimeCore

@MainActor
final class DeviceVisibilityModel: ObservableObject {
	static let shared = DeviceVisibilityModel()

	@Published private(set) var hiddenDeviceIDs: Set<String>
	private let store: HiddenDeviceStore

	private init() {
		self.store = HiddenDeviceStore()
		self.hiddenDeviceIDs = store.hiddenDeviceIDs()
	}

	func hide(_ deviceID: String) {
		guard let ids = try? store.hide(deviceID) else { return }
		hiddenDeviceIDs = ids
	}

	func unhide(_ deviceID: String) {
		guard let ids = try? store.unhide(deviceID) else { return }
		hiddenDeviceIDs = ids
	}

	func reload() {
		hiddenDeviceIDs = store.hiddenDeviceIDs()
	}
}
