import Foundation

public protocol UsageReporting: Sendable {
	func report(for query: UsageQuery) async throws -> UsageReport
	func devices() async throws -> [DeviceInfo]
	func status() async -> [SourceStatus]
	func suggestions() async -> UsageSuggestions
	func refreshSync() async throws -> SyncRefreshResult
}

public extension UsageReporting {
	func refreshSync() async throws -> SyncRefreshResult {
		SyncRefreshResult(syncedMacs: 0, message: "Sync refresh is not available on this device.", syncedAt: nil)
	}

	func suggestions() async -> UsageSuggestions {
		let devicesList = (try? await devices()) ?? []
		return UsageSuggestions(devices: devicesList.map { UsageSuggestion(id: $0.id, name: $0.name, detail: $0.platform) })
	}
}

public struct UsageSnapshotFile: Codable, Sendable {
	public var generatedAt: Date
	public var samples: [UsageSample]
	public var devices: [DeviceInfo]
	public var sources: [SourceStatus]
	public var notes: [String]

	public init(generatedAt: Date = Date(), samples: [UsageSample], devices: [DeviceInfo], sources: [SourceStatus] = [], notes: [String] = []) {
		self.generatedAt = generatedAt
		self.samples = samples
		self.devices = devices
		self.sources = sources
		self.notes = notes
	}
}

public enum LibreScreenTimePaths {
	public static func applicationSupportDirectory() -> URL {
#if os(iOS)
		if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: LibreScreenTimeVersion.appGroupIdentifier) {
			return container
		}
		return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/LibreScreenTime", isDirectory: true)
#else
		let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
		return base.appendingPathComponent("LibreScreenTime", isDirectory: true)
#endif
	}

	public static func defaultSnapshotURL() -> URL {
		applicationSupportDirectory().appendingPathComponent("snapshot.json")
	}

	public static func defaultConfigURL() -> URL {
		applicationSupportDirectory().appendingPathComponent("config.json")
	}

	public static func defaultRetentionURL(home: URL? = nil) -> URL {
#if os(iOS)
		return applicationSupportDirectory().appendingPathComponent("retention.json")
#else
		let base = home ?? FileManager.default.homeDirectoryForCurrentUser
		return base.appendingPathComponent("Library/Application Support/LibreScreenTime/retention.json", isDirectory: false)
#endif
	}

	public static func defaultHiddenDevicesURL(home: URL? = nil) -> URL {
#if os(iOS)
		return applicationSupportDirectory().appendingPathComponent("hidden-devices.json")
#else
		let base = home ?? FileManager.default.homeDirectoryForCurrentUser
		return base.appendingPathComponent("Library/Application Support/LibreScreenTime/hidden-devices.json", isDirectory: false)
#endif
	}

	public static func defaultDeviceAliasesURL(home: URL? = nil) -> URL {
#if os(iOS)
		let base = home ?? URL(fileURLWithPath: NSHomeDirectory())
#else
		let base = home ?? FileManager.default.homeDirectoryForCurrentUser
#endif
		return base.appendingPathComponent("Library/Application Support/LibreScreenTime/device-aliases.json", isDirectory: false)
	}

	public static func defaultDeviceColorsURL(home: URL? = nil) -> URL {
#if os(iOS)
		let base = home ?? URL(fileURLWithPath: NSHomeDirectory())
#else
		let base = home ?? FileManager.default.homeDirectoryForCurrentUser
#endif
		return base.appendingPathComponent("Library/Application Support/LibreScreenTime/device-colors.json", isDirectory: false)
	}
}

public enum SnapshotStore {
	public static func write(_ snapshot: UsageSnapshotFile, to url: URL) throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let data = try JSONCoding.encode(snapshot)
		try data.write(to: url, options: [.atomic])
	}

	public static func read(from url: URL) throws -> UsageSnapshotFile {
		guard FileManager.default.fileExists(atPath: url.path) else {
			throw LibreScreenTimeError.snapshotMissing(url.path)
		}
		let data = try Data(contentsOf: url)
		return try JSONCoding.decoder().decode(UsageSnapshotFile.self, from: data)
	}
}

public struct SnapshotReporting: UsageReporting {
	public let snapshotURL: URL

	public init(snapshotURL: URL = LibreScreenTimePaths.defaultSnapshotURL()) {
		self.snapshotURL = snapshotURL
	}

	public func report(for query: UsageQuery) async throws -> UsageReport {
		let snapshot = try SnapshotStore.read(from: snapshotURL)
		var notes = snapshot.notes
		notes.append("Report generated from the cached snapshot at \(TimeSupport.iso8601(snapshot.generatedAt)).")
		return UsageAnalytics.report(samples: snapshot.samples, devices: snapshot.devices, query: query, sources: snapshot.sources, notes: notes, generatedAt: snapshot.generatedAt)
	}

	public func devices() async throws -> [DeviceInfo] {
		try SnapshotStore.read(from: snapshotURL).devices
	}

	public func status() async -> [SourceStatus] {
		(try? SnapshotStore.read(from: snapshotURL))?.sources ?? []
	}

	public func suggestions() async -> UsageSuggestions {
		guard let snapshot = try? SnapshotStore.read(from: snapshotURL) else { return .empty }
		let apps = Dictionary(grouping: snapshot.samples.filter { $0.kind == .application }, by: { $0.identifier }).map { key, values in
			UsageSuggestion(id: key, name: values.compactMap(\.name).first ?? key)
		}.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
		let sites = Set(snapshot.samples.filter { $0.kind == .website }.map { UsageAnalytics.normalizeDomainFilter($0.identifier) }).sorted()
		return UsageSuggestions(
			devices: snapshot.devices.map { UsageSuggestion(id: $0.id, name: $0.name, detail: $0.platform) },
			applications: apps,
			websites: sites.map { UsageSuggestion(id: $0, name: $0) }
		)
	}
}

public final class LibreScreenTimeRuntime: @unchecked Sendable {
	public static let shared = LibreScreenTimeRuntime()
	private let lock = NSLock()
	private var provider: (any UsageReporting)?
	private var snapshotURL: URL = LibreScreenTimePaths.defaultSnapshotURL()

	private init() {}

	public func register(_ provider: any UsageReporting) {
		lock.lock()
		self.provider = provider
		lock.unlock()
	}

	public func registerSnapshotURL(_ url: URL) {
		lock.lock()
		snapshotURL = url
		lock.unlock()
	}

	public var current: any UsageReporting {
		lock.lock()
		let registered = provider
		let url = snapshotURL
		lock.unlock()
		return registered ?? SnapshotReporting(snapshotURL: url)
	}
}
