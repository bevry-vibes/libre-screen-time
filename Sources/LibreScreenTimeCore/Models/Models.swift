import Foundation

public enum LibreScreenTimeVersion {
	public static let string = "0.3.4"
	public static let appGroupIdentifier = "group.com.bevry.libre-screen-time"
	public static let macBundleIdentifier = "com.bevry.libre-screen-time"
	public static let defaultHTTPPort = 47129
	public static let defaultSyncPort = 47130
}

public enum LibreScreenTimeError: Error, LocalizedError, Sendable, Equatable {
	case fullDiskAccessRequired([String])
	case noDataSources
	case deviceAccessUnavailable(String)
	case invalidQuery(String)
	case snapshotMissing(String)
	case serverFailure(String)

	public var errorDescription: String? {
		switch self {
		case .fullDiskAccessRequired(let paths):
			return "Folder access is required to read Screen Time data. Open System Settings > Privacy & Security > Files & Folders. If Libre Screen Time.app is not listed, click + > Choose App… and select it. Click the info button beside Libre Screen Time.app, click +, and grant only these folders: " + paths.joined(separator: ", ") + ". The app detects the grant automatically."
		case .noDataSources:
			return "No Screen Time data source is available on this device."
		case .deviceAccessUnavailable(let reason):
			return "Screen Time data access is unavailable: " + reason
		case .invalidQuery(let reason):
			return "Invalid query: " + reason
		case .snapshotMissing(let path):
			return "No cached Screen Time snapshot exists at " + path
		case .serverFailure(let reason):
			return "Server failure: " + reason
		}
	}
}

public struct DeviceInfo: Codable, Sendable, Hashable, Identifiable {
	public var id: String
	public var name: String
	public var model: String
	public var platform: String
	public var isLocal: Bool

	public init(id: String, name: String, model: String, platform: String, isLocal: Bool) {
		self.id = id
		self.name = name
		self.model = model
		self.platform = platform
		self.isLocal = isLocal
	}

	public static let localID = "local"
}

public struct SourceStatus: Codable, Sendable, Hashable, Identifiable {
	public var id: String
	public var path: String
	public var available: Bool
	public var readable: Bool
	public var recordCount: Int?
	public var note: String

	public init(id: String, path: String, available: Bool, readable: Bool, recordCount: Int? = nil, note: String = "") {
		self.id = id
		self.path = path
		self.available = available
		self.readable = readable
		self.recordCount = recordCount
		self.note = note
	}
}

public struct UsageQuery: Codable, Sendable, Hashable {
	public var start: Date
	public var end: Date
	public var deviceIDs: [String]
	public var applications: [String]
	public var websites: [String]
	public var includeSyncedDevices: Bool
	public var thresholdSeconds: Double?

	public init(
		start: Date,
		end: Date,
		deviceIDs: [String] = [],
		applications: [String] = [],
		websites: [String] = [],
		includeSyncedDevices: Bool = true,
		thresholdSeconds: Double? = nil
	) {
		self.start = start
		self.end = end
		self.deviceIDs = deviceIDs
		self.applications = applications
		self.websites = websites
		self.includeSyncedDevices = includeSyncedDevices
		self.thresholdSeconds = thresholdSeconds
	}

	public static func today(now: Date = Date(), calendar: Calendar = .current, deviceIDs: [String] = [], applications: [String] = [], websites: [String] = [], includeSyncedDevices: Bool = true, thresholdSeconds: Double? = nil) -> UsageQuery {
		let start = calendar.startOfDay(for: now)
		return UsageQuery(start: start, end: max(now, start), deviceIDs: deviceIDs, applications: applications, websites: websites, includeSyncedDevices: includeSyncedDevices, thresholdSeconds: thresholdSeconds)
	}

	public var hasContentFilter: Bool {
		!applications.isEmpty || !websites.isEmpty
	}

	public var hasDeviceFilter: Bool {
		!deviceIDs.isEmpty
	}
}

public struct UsageItem: Codable, Sendable, Hashable, Identifiable {
	public var identifier: String
	public var name: String
	public var category: String?
	public var seconds: Double
	public var isEstimate: Bool
	public var deviceSeconds: [String: Double]

	public var id: String { identifier + "|" + (category ?? "") }

	public init(identifier: String, name: String, category: String? = nil, seconds: Double, isEstimate: Bool = false, deviceSeconds: [String: Double] = [:]) {
		self.identifier = identifier
		self.name = name
		self.category = category
		self.seconds = seconds
		self.isEstimate = isEstimate
		self.deviceSeconds = deviceSeconds
	}

	enum CodingKeys: String, CodingKey {
		case identifier, name, category, seconds, isEstimate, deviceSeconds
	}

	public init(from decoder: Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		identifier = try container.decode(String.self, forKey: .identifier)
		name = try container.decode(String.self, forKey: .name)
		category = try container.decodeIfPresent(String.self, forKey: .category)
		seconds = try container.decode(Double.self, forKey: .seconds)
		isEstimate = try container.decodeIfPresent(Bool.self, forKey: .isEstimate) ?? false
		deviceSeconds = try container.decodeIfPresent([String: Double].self, forKey: .deviceSeconds) ?? [:]
	}

	public func encode(to encoder: Encoder) throws {
		var container = encoder.container(keyedBy: CodingKeys.self)
		try container.encode(identifier, forKey: .identifier)
		try container.encode(name, forKey: .name)
		try container.encodeIfPresent(category, forKey: .category)
		try container.encode(seconds, forKey: .seconds)
		try container.encode(isEstimate, forKey: .isEstimate)
		try container.encode(deviceSeconds, forKey: .deviceSeconds)
	}
}

public struct DeviceUsage: Codable, Sendable, Hashable, Identifiable {
	public var deviceID: String
	public var deviceName: String
	public var platform: String
	public var seconds: Double
	public var isEstimate: Bool

	public var id: String { deviceID }

	public init(deviceID: String, deviceName: String, platform: String, seconds: Double, isEstimate: Bool = false) {
		self.deviceID = deviceID
		self.deviceName = deviceName
		self.platform = platform
		self.seconds = seconds
		self.isEstimate = isEstimate
	}
}

public struct ThresholdEvaluation: Codable, Sendable, Hashable {
	public var thresholdSeconds: Double
	public var totalSeconds: Double
	public var exceeded: Bool
	public var deltaSeconds: Double
	public var certainty: String
	public var granularitySeconds: Double?

	public init(thresholdSeconds: Double, totalSeconds: Double, exceeded: Bool, certainty: String, granularitySeconds: Double? = nil) {
		self.thresholdSeconds = thresholdSeconds
		self.totalSeconds = totalSeconds
		self.exceeded = exceeded
		self.deltaSeconds = totalSeconds - thresholdSeconds
		self.certainty = certainty
		self.granularitySeconds = granularitySeconds
	}
}

public struct UsageReport: Codable, Sendable, Hashable {
	public var rangeStart: Date
	public var rangeEnd: Date
	public var generatedAt: Date
	public var totalSeconds: Double
	public var totalIsEstimate: Bool
	public var certainty: String
	public var applications: [UsageItem]
	public var websites: [UsageItem]
	public var devices: [DeviceUsage]
	public var filters: AppliedFilters
	public var threshold: ThresholdEvaluation?
	public var sources: [SourceStatus]
	public var notes: [String]

	public struct AppliedFilters: Codable, Sendable, Hashable {
		public var devices: [String]
		public var applications: [String]
		public var websites: [String]
		public var includeSyncedDevices: Bool

		public init(devices: [String], applications: [String], websites: [String], includeSyncedDevices: Bool) {
			self.devices = devices
			self.applications = applications
			self.websites = websites
			self.includeSyncedDevices = includeSyncedDevices
		}
	}
}

public struct UsageSuggestion: Codable, Sendable, Hashable, Identifiable {
	public var id: String
	public var name: String
	public var detail: String?

	public init(id: String, name: String, detail: String? = nil) {
		self.id = id
		self.name = name
		self.detail = detail
	}
}

public struct UsageSuggestions: Codable, Sendable, Hashable {
	public var devices: [UsageSuggestion]
	public var applications: [UsageSuggestion]
	public var websites: [UsageSuggestion]

	public init(devices: [UsageSuggestion] = [], applications: [UsageSuggestion] = [], websites: [UsageSuggestion] = []) {
		self.devices = devices
		self.applications = applications
		self.websites = websites
	}

	public static let empty = UsageSuggestions()
}
