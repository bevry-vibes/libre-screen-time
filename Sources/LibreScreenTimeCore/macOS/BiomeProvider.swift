#if os(macOS)
import Foundation

public struct BiomeEvent: Sendable, Equatable {
	public var bundleID: String
	public var date: Date
	public var starting: Bool
	public var trusted: Bool?

	public init(bundleID: String, date: Date, starting: Bool, trusted: Bool? = nil) {
		self.bundleID = bundleID
		self.date = date
		self.starting = starting
		self.trusted = trusted
	}
}

public struct BiomeSpell: Sendable, Equatable {
	public var bundleID: String
	public var start: Date
	public var end: Date
	public var trusted: Bool?

	public init(bundleID: String, start: Date, end: Date, trusted: Bool? = nil) {
		self.bundleID = bundleID
		self.start = start
		self.end = end
		self.trusted = trusted
	}
}

public enum BiomeDecoder {
	public static func screenTimeAppUsageEvent(from payload: Data) -> BiomeEvent? {
		let fields = Protobuf.decode(payload)
		guard let bundleID = Protobuf.string(fields, 3), !bundleID.isEmpty,
			let seconds = Protobuf.double(fields, 2) else { return nil }
		let starting = (Protobuf.integer(fields, 1) ?? 0) == 1
		let trusted = Protobuf.integer(fields, 5).map { $0 == 1 }
		return BiomeEvent(bundleID: bundleID, date: Date(timeIntervalSince1970: seconds), starting: starting, trusted: trusted)
	}

	public static func inFocusEvent(from payload: Data) -> BiomeEvent? {
		let fields = Protobuf.decode(payload)
		guard let bundleID = Protobuf.string(fields, 6), !bundleID.isEmpty,
			let seconds = Protobuf.double(fields, 4) else { return nil }
		let starting = (Protobuf.integer(fields, 3) ?? 0) == 1
		return BiomeEvent(bundleID: bundleID, date: TimeSupport.date(coreData: seconds), starting: starting)
	}

	public static func webUsageSamples(from records: [SEGBRecord], in interval: DateInterval, now: Date) -> [UsageSample] {
		struct WebEvent {
			var uuid: String
			var time: Date
			var type: UInt64
			var domain: String
			var bundleID: String
		}
		var events: [WebEvent] = []
		let windowStart = interval.start.addingTimeInterval(-7200)
		let windowEnd = interval.end.addingTimeInterval(7200)
		for record in records where record.state == .written && record.checksumMatches {
			let fields = Protobuf.decode(record.payload)
			guard let uuidData = Protobuf.bytes(fields, 1),
				let seconds = Protobuf.double(fields, 2),
				let type = Protobuf.integer(fields, 3),
				let domain = Protobuf.string(fields, 5), !domain.isEmpty,
				let bundleID = Protobuf.string(fields, 6), !bundleID.isEmpty else { continue }
			let time = TimeSupport.date(coreData: seconds)
			guard time >= windowStart, time <= windowEnd else { continue }
			events.append(WebEvent(uuid: uuidData.map { String(format: "%02x", $0) }.joined(), time: time, type: type, domain: domain, bundleID: bundleID))
		}
		var grouped: [String: [WebEvent]] = [:]
		for event in events {
			grouped[event.uuid, default: []].append(event)
		}
		var samples: [UsageSample] = []
		for (_, visits) in grouped {
			let sorted = visits.sorted { $0.time < $1.time }
			guard let first = sorted.first, let last = sorted.last else { continue }
			let startEvent = sorted.first(where: { $0.type == 3 }) ?? first
			let endEvent = sorted.last(where: { $0.type == 1 }) ?? last
			let start = startEvent.time
			let end = min(endEvent.time, start.addingTimeInterval(UsageAnalytics.maxWebsiteVisitDuration))
			guard end > start else { continue }
			let domain = UsageAnalytics.normalizeDomainFilter(first.domain)
			guard !domain.isEmpty else { continue }
			samples.append(UsageSample(
				kind: .website,
				identifier: domain,
				name: domain,
				browserID: first.bundleID,
				deviceID: DeviceInfo.localID,
				start: start,
				end: end,
				source: "biome.web"
			))
		}
		return samples.sorted { $0.start < $1.start }
	}
}

public struct BiomeProvider: Sendable {
	public static let pseudoBundleIDs: Set<String> = [
		"com.apple.loginwindow",
		"com.apple.IdleScreen",
		"com.apple.springboard",
		"com.apple.backboardd",
	]

	public let home: URL

	public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
		self.home = home
	}

	public var streamRoot: URL {
		home.appendingPathComponent("Library/Biome/streams/restricted", isDirectory: true)
	}

	public var syncDatabaseURL: URL {
		home.appendingPathComponent("Library/Biome/sync/sync.db", isDirectory: false)
	}

	public func streamDirectory(_ name: String) -> URL {
		streamRoot.appendingPathComponent(name, isDirectory: true)
	}

	public func screenTimeLocalDirectory() -> URL {
		streamDirectory("ScreenTime.AppUsage").appendingPathComponent("local", isDirectory: true)
	}

	public func inFocusLocalDirectory() -> URL {
		streamDirectory("App.InFocus").appendingPathComponent("local", isDirectory: true)
	}

	public func inFocusRemoteRoot() -> URL {
		streamDirectory("App.InFocus").appendingPathComponent("remote", isDirectory: true)
	}

	public func webUsageLocalDirectory() -> URL {
		streamDirectory("App.WebUsage").appendingPathComponent("local", isDirectory: true)
	}

	public static func spells(from events: [BiomeEvent], now: Date, maxOpenSpell: TimeInterval = 1800) -> [BiomeSpell] {
		let sorted = events.sorted { lhs, rhs in
			if lhs.date != rhs.date { return lhs.date < rhs.date }
			return lhs.starting && !rhs.starting
		}
		var open: [String: (start: Date, trusted: Bool?)] = [:]
		var spells: [BiomeSpell] = []
		for event in sorted {
			if event.starting {
				for (bundleID, value) in open where bundleID != event.bundleID {
					if event.date > value.start {
						spells.append(BiomeSpell(bundleID: bundleID, start: value.start, end: event.date, trusted: value.trusted))
					}
					open.removeValue(forKey: bundleID)
				}
				if open[event.bundleID] == nil {
					open[event.bundleID] = (event.date, event.trusted)
				}
			} else {
				if let value = open.removeValue(forKey: event.bundleID), event.date > value.start {
					spells.append(BiomeSpell(bundleID: event.bundleID, start: value.start, end: event.date, trusted: value.trusted))
				}
			}
		}
		for (bundleID, value) in open {
			let end = min(now, value.start.addingTimeInterval(maxOpenSpell))
			if end > value.start {
				spells.append(BiomeSpell(bundleID: bundleID, start: value.start, end: end, trusted: value.trusted))
			}
		}
		return spells.sorted { lhs, rhs in
			if lhs.start != rhs.start { return lhs.start < rhs.start }
			return lhs.bundleID < rhs.bundleID
		}
	}

	private static func mapReadError(_ error: Error, path: String) -> LibreScreenTimeError {
		let nsError = error as NSError
		if nsError.domain == NSPOSIXErrorDomain && (nsError.code == Int(EACCES) || nsError.code == Int(EPERM)) {
			return .fullDiskAccessRequired([path])
		}
		if nsError.domain == NSCocoaErrorDomain && (nsError.code == NSFileReadNoPermissionError || nsError.code == 257) {
			return .fullDiskAccessRequired([path])
		}
		return .noDataSources
	}

	public func readRecords(directory: URL, in interval: DateInterval, margin: TimeInterval = 7200) throws -> (records: [SEGBRecord], available: Bool) {
		let fileManager = FileManager.default
		var isDirectory: ObjCBool = false
		guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
			return ([], false)
		}
		let names: [String]
		do {
			names = try fileManager.contentsOfDirectory(atPath: directory.path)
		} catch {
			throw Self.mapReadError(error, path: directory.path)
		}
		let relevant = BiomeFiles.relevantNames(names, overlapping: interval, margin: margin)
		var records: [SEGBRecord] = []
		for name in relevant {
			let url = directory.appendingPathComponent(name)
			let data: Data
			do {
				data = try Data(contentsOf: url)
			} catch {
				throw Self.mapReadError(error, path: url.path)
			}
			records.append(contentsOf: SEGBParser.records(in: data))
		}
		return (records, true)
	}

	public func appSamples(directory: URL, deviceID: String, deviceName: String?, deviceModel: String?, source: String, decoder: (Data) -> BiomeEvent?, in interval: DateInterval, now: Date) throws -> (samples: [UsageSample], records: Int, available: Bool) {
		let (records, available) = try readRecords(directory: directory, in: interval)
		let windowStart = interval.start.addingTimeInterval(-7200)
		let windowEnd = interval.end.addingTimeInterval(7200)
		let events = records
			.filter { $0.state == .written && $0.checksumMatches }
			.compactMap { decoder($0.payload) }
			.filter { $0.date >= windowStart && $0.date <= windowEnd }
		let spells = Self.spells(from: events, now: now)
		let samples = spells.compactMap { spell -> UsageSample? in
			guard !Self.pseudoBundleIDs.contains(spell.bundleID) else { return nil }
			return UsageSample(
				kind: .application,
				identifier: spell.bundleID,
				name: nil,
				deviceID: deviceID,
				deviceName: deviceName,
				deviceModel: deviceModel,
				start: spell.start,
				end: spell.end,
				source: source
			)
		}
		return (samples, records.filter { $0.state == .written }.count, available)
	}

	public func localAppSamples(in interval: DateInterval, now: Date, deviceName: String?) throws -> (samples: [UsageSample], records: Int, available: Bool) {
		try appSamples(
			directory: screenTimeLocalDirectory(),
			deviceID: DeviceInfo.localID,
			deviceName: deviceName,
			deviceModel: "Mac",
			source: "biome.screentime",
			decoder: BiomeDecoder.screenTimeAppUsageEvent(from:),
			in: interval,
			now: now
		)
	}

	public func remoteDeviceIDs() throws -> [String] {
		let root = inFocusRemoteRoot()
		var isDirectory: ObjCBool = false
		guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else { return [] }
		do {
			let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
			return entries.filter { url in
				guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
				let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
				let dataFiles = names.filter { BiomeFiles.creation(of: $0) != nil }
				guard !dataFiles.isEmpty else { return false }
				for name in dataFiles {
					guard let data = try? Data(contentsOf: url.appendingPathComponent(name)) else { continue }
					if SEGBParser.records(in: data).contains(where: { $0.state == .written }) { return true }
				}
				return false
			}.map(\.lastPathComponent).sorted()
		} catch {
			throw Self.mapReadError(error, path: root.path)
		}
	}

	public func remoteAppSamples(deviceID: String, deviceName: String?, deviceModel: String?, in interval: DateInterval, now: Date) throws -> (samples: [UsageSample], records: Int, available: Bool) {
		let directory = inFocusRemoteRoot().appendingPathComponent(deviceID, isDirectory: true)
		return try appSamples(
			directory: directory,
			deviceID: deviceID,
			deviceName: deviceName,
			deviceModel: deviceModel,
			source: "biome.infocus.remote",
			decoder: BiomeDecoder.inFocusEvent(from:),
			in: interval,
			now: now
		)
	}

	public func webSamples(in interval: DateInterval, now: Date) throws -> (samples: [UsageSample], records: Int, available: Bool) {
		let (records, available) = try readRecords(directory: webUsageLocalDirectory(), in: interval)
		let samples = BiomeDecoder.webUsageSamples(from: records, in: interval, now: now)
		return (samples, records.filter { $0.state == .written }.count, available)
	}

	public func syncPeers() -> [String: (name: String?, model: String?, platform: Int?)] {
		guard FileManager.default.fileExists(atPath: syncDatabaseURL.path) else { return [:] }
		guard let snapshot = try? SQLiteSnapshot(url: syncDatabaseURL) else { return [:] }
		var peers: [String: (name: String?, model: String?, platform: Int?)] = [:]
		try? snapshot.query("SELECT device_identifier, name, model, platform FROM DevicePeer") { row in
			guard let identifier = row.column(0).string, !identifier.isEmpty else { return }
			let name = row.column(1).string?.trimmingCharacters(in: .whitespacesAndNewlines)
			let model = row.column(2).string?.trimmingCharacters(in: .whitespacesAndNewlines)
			let platform = row.column(3).int.map { Int($0) }
			peers[identifier] = (name: (name?.isEmpty ?? true) ? nil : name, model: (model?.isEmpty ?? true) ? nil : model, platform: platform)
		}
		return peers
	}

	public static func platformName(_ code: Int?) -> String {
		switch code {
		case 1: return "iPadOS"
		case 2: return "iOS"
		case 3, 4: return "macOS"
		case 5: return "tvOS"
		case 6: return "watchOS"
		case 7: return "HomePod"
		case 8: return "visionOS"
		default: return "Device"
		}
	}

	public static func fallbackDeviceName(platform code: Int?, identifier: String) -> String {
		let prefix = String(identifier.prefix(8))
		switch code {
		case 1: return "Synced iPad \(prefix)"
		case 2: return "Synced iPhone \(prefix)"
		case 3, 4: return "Synced Mac \(prefix)"
		case 5: return "Synced Apple TV \(prefix)"
		case 6: return "Synced Apple Watch \(prefix)"
		case 7: return "Synced HomePod \(prefix)"
		case 8: return "Synced Vision device \(prefix)"
		default: return "Synced device \(prefix)"
		}
	}

	public func oldestDataDate() -> Date? {
		let fileManager = FileManager.default
		var oldest: Date?
		func scan(_ directory: URL) {
			guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
			for name in names {
				guard let date = BiomeFiles.creation(of: name) else { continue }
				if oldest == nil || date < oldest! { oldest = date }
			}
		}
		scan(screenTimeLocalDirectory())
		scan(inFocusLocalDirectory())
		scan(webUsageLocalDirectory())
		let remoteRoot = inFocusRemoteRoot()
		if let devices = try? fileManager.contentsOfDirectory(at: remoteRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
			for device in devices {
				guard (try? device.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
				scan(device)
			}
		}
		return oldest
	}

	public func deviceDirectory(now: Date = Date()) throws -> [DeviceInfo] {
		let localName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
		var devices: [DeviceInfo] = [DeviceInfo(id: DeviceInfo.localID, name: localName, model: "Mac", platform: "macOS", isLocal: true)]
		let peers = syncPeers()
		let remoteIDs = try remoteDeviceIDs()
		for id in remoteIDs {
			let peer = peers[id]
			let name = peer?.name ?? Self.fallbackDeviceName(platform: peer?.platform, identifier: id)
			let platform = Self.platformName(peer?.platform)
			let model = peer?.model ?? "Unknown"
			devices.append(DeviceInfo(id: id, name: name, model: model, platform: platform, isLocal: false))
		}
		return devices
	}
}
#endif
