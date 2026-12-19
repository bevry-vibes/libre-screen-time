import Foundation

public enum UsageKind: String, Codable, Sendable, Hashable {
	case application
	case website
}

public struct UsageSample: Codable, Sendable, Hashable {
	public var kind: UsageKind
	public var identifier: String
	public var name: String?
	public var category: String?
	public var browserID: String?
	public var deviceID: String
	public var deviceName: String?
	public var deviceModel: String?
	public var start: Date
	public var end: Date
	public var source: String
	public var isEstimate: Bool

	public init(
		kind: UsageKind,
		identifier: String,
		name: String? = nil,
		category: String? = nil,
		browserID: String? = nil,
		deviceID: String = DeviceInfo.localID,
		deviceName: String? = nil,
		deviceModel: String? = nil,
		start: Date,
		end: Date,
		source: String,
		isEstimate: Bool = false
	) {
		self.kind = kind
		self.identifier = identifier
		self.name = name
		self.category = category
		self.browserID = browserID
		self.deviceID = deviceID
		self.deviceName = deviceName
		self.deviceModel = deviceModel
		self.start = start
		self.end = end
		self.source = source
		self.isEstimate = isEstimate
	}

	public var duration: TimeInterval {
		max(0, end.timeIntervalSince(start))
	}
}
