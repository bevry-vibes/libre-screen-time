import Foundation
import AppIntents

public struct ScreenTimeDeviceEntity: AppEntity, Sendable {
	public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Device" }
	public static var defaultQuery: ScreenTimeDeviceQuery { ScreenTimeDeviceQuery() }

	public var id: String
	public var name: String
	public var platform: String?

	public init(id: String, name: String, platform: String? = nil) {
		self.id = id
		self.name = name
		self.platform = platform
	}

	public init(device: DeviceInfo) {
		self.init(id: device.id, name: device.name, platform: device.platform)
	}

	public var displayRepresentation: DisplayRepresentation {
		var subtitle: LocalizedStringResource?
		if let platform { subtitle = "\(platform)" }
		return DisplayRepresentation(title: "\(name)", subtitle: subtitle)
	}
}

public struct ScreenTimeDeviceQuery: EntityQuery {
	public init() {}

	public func entities(for identifiers: [String]) async throws -> [ScreenTimeDeviceEntity] {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		return identifiers.map { id in
			if let match = suggestions.devices.first(where: { $0.id == id }) {
				return ScreenTimeDeviceEntity(id: match.id, name: match.name, platform: match.detail)
			}
			return ScreenTimeDeviceEntity(id: id, name: id == DeviceInfo.localID ? "This Device" : id, platform: nil)
		}
	}

	public func suggestedEntities() async throws -> [ScreenTimeDeviceEntity] {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		return suggestions.devices.map { ScreenTimeDeviceEntity(id: $0.id, name: $0.name, platform: $0.detail) }
	}
}

public struct ScreenTimeAppEntity: AppEntity, Sendable {
	public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Application" }
	public static var defaultQuery: ScreenTimeAppQuery { ScreenTimeAppQuery() }

	public var id: String
	public var name: String

	public init(id: String, name: String) {
		self.id = id
		self.name = name
	}

	public var displayRepresentation: DisplayRepresentation {
		DisplayRepresentation(title: "\(name)", subtitle: "\(id)")
	}
}

public struct ScreenTimeAppQuery: EntityQuery {
	public init() {}

	public func entities(for identifiers: [String]) async throws -> [ScreenTimeAppEntity] {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		return identifiers.map { id in
			if let match = suggestions.applications.first(where: { $0.id == id }) {
				return ScreenTimeAppEntity(id: match.id, name: match.name)
			}
			return ScreenTimeAppEntity(id: id, name: id)
		}
	}

	public func suggestedEntities() async throws -> [ScreenTimeAppEntity] {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		return suggestions.applications.map { ScreenTimeAppEntity(id: $0.id, name: $0.name) }
	}
}

public struct ScreenTimeWebsiteEntity: AppEntity, Sendable {
	public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Website" }
	public static var defaultQuery: ScreenTimeWebsiteQuery { ScreenTimeWebsiteQuery() }

	public var id: String
	public var name: String

	public init(id: String, name: String) {
		self.id = id
		self.name = name
	}

	public var displayRepresentation: DisplayRepresentation {
		DisplayRepresentation(title: "\(name)")
	}
}

public struct ScreenTimeWebsiteQuery: EntityQuery {
	public init() {}

	public func entities(for identifiers: [String]) async throws -> [ScreenTimeWebsiteEntity] {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		return identifiers.map { id in
			if let match = suggestions.websites.first(where: { $0.id == id }) {
				return ScreenTimeWebsiteEntity(id: match.id, name: match.name)
			}
			return ScreenTimeWebsiteEntity(id: id, name: id)
		}
	}

	public func suggestedEntities() async throws -> [ScreenTimeWebsiteEntity] {
		let suggestions = await LibreScreenTimeRuntime.shared.current.suggestions()
		return suggestions.websites.map { ScreenTimeWebsiteEntity(id: $0.id, name: $0.name) }
	}
}
