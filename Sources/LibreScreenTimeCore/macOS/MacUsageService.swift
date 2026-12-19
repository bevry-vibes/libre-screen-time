#if os(macOS)
import Foundation
import AppKit

public final class MacUsageService: UsageReporting, @unchecked Sendable {
	public let home: URL
	public let now: @Sendable () -> Date
	public let biome: BiomeProvider
	public let knowledge: KnowledgeCProvider
	public let deviceAliases: DeviceAliasStore

	public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, now: @escaping @Sendable () -> Date = { Date() }, deviceAliases: DeviceAliasStore? = nil) {
		self.home = home
		self.now = now
		self.biome = BiomeProvider(home: home)
		self.knowledge = KnowledgeCProvider(home: home)
		self.deviceAliases = deviceAliases ?? DeviceAliasStore(url: LibreScreenTimePaths.defaultDeviceAliasesURL(home: home))
	}

	public struct Collection: Sendable {
		public var samples: [UsageSample]
		public var devices: [DeviceInfo]
		public var sources: [SourceStatus]
		public var notes: [String]
	}

	public static let knownAppNames: [String: String] = [
		"com.apple.mobilesafari": "Safari",
		"com.apple.mobilemail": "Mail",
		"com.apple.mobilesms": "Messages",
		"com.apple.mobileslideshow": "Photos",
		"com.apple.mobiletimer": "Clock",
		"com.apple.Maps": "Maps",
		"com.apple.MobileAddressBook": "Contacts",
		"com.apple.mobilecal": "Calendar",
		"com.apple.mobilenotes": "Notes",
		"com.apple.AppStore": "App Store",
		"com.apple.Music": "Music",
		"com.apple.Podcasts": "Podcasts",
		"com.apple.tv": "TV",
		"com.apple.Health": "Health",
		"com.apple.Fitness": "Fitness",
		"com.apple.Preferences": "Settings",
		"com.apple.camera": "Camera",
		"com.apple.weather": "Weather",
		"com.apple.mobilephone": "Phone",
		"com.apple.facetime": "FaceTime",
		"com.apple.shortcuts": "Shortcuts",
		"com.apple.Translate": "Translate",
		"com.apple.news": "News",
		"com.apple.iBooks": "Books",
		"com.apple.DocumentsApp": "Files",
		"com.apple.Safari": "Safari",
		"com.apple.finder": "Finder",
		"com.apple.Terminal": "Terminal",
		"com.apple.iCal": "Calendar",
		"com.apple.mail": "Mail",
		"com.apple.MobileSMS": "Messages",
		"com.apple.Photos": "Photos",
		"com.apple.Notes": "Notes",
		"com.apple.reminders": "Reminders",
		"com.apple.systempreferences": "System Settings",
		"com.mitchellh.ghostty": "Ghostty",
		"com.microsoft.VSCode": "Visual Studio Code",
		"com.google.Chrome": "Google Chrome",
		"org.mozilla.firefox": "Firefox",
		"com.tinyspeck.slackmacgap": "Slack",
		"com.hnc.Discord": "Discord",
		"com.hammerandchisel.discord": "Discord",
		"net.whatsapp.WhatsApp": "WhatsApp",
		"com.spotify.client": "Spotify",
		"com.apple.dt.Xcode": "Xcode",
		"com.apple.mobileipod": "Videos",
	]

	public func collect(in interval: DateInterval, readingRemoteDevices: Bool = true) throws -> Collection {
		let current = now()
		var sources: [SourceStatus] = []
		var notes: [String] = []
		var devices: [DeviceInfo]
		var deviceError: LibreScreenTimeError?
		do {
			devices = applyingAliases(to: try biome.deviceDirectory(now: current))
		} catch let error as LibreScreenTimeError {
			deviceError = error
			let localName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
			devices = applyingAliases(to: [DeviceInfo(id: DeviceInfo.localID, name: localName, model: "Mac", platform: "macOS", isLocal: true)])
		}
		let deviceNames = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })

		var samples: [UsageSample] = []
		var accessErrors: [String] = []
		var anyReadable = false

		// Biome local Mac app usage.
		var biomeLocalAvailable = false
		var biomeLocalSamples: [UsageSample] = []
		do {
			let result = try biome.localAppSamples(in: interval, now: current, deviceName: deviceNames[DeviceInfo.localID]?.name)
			biomeLocalAvailable = result.available
			biomeLocalSamples = result.samples
			if result.available {
				anyReadable = true
				sources.append(SourceStatus(id: "biome.screentime", path: biome.screenTimeLocalDirectory().path, available: true, readable: true, recordCount: result.records, note: "Local Mac application usage."))
			} else {
				sources.append(SourceStatus(id: "biome.screentime", path: biome.screenTimeLocalDirectory().path, available: false, readable: false, note: "Stream folder not found."))
			}
		} catch let error as LibreScreenTimeError {
			if case .fullDiskAccessRequired(let paths) = error { accessErrors.append(contentsOf: paths) }
			sources.append(SourceStatus(id: "biome.screentime", path: biome.screenTimeLocalDirectory().path, available: true, readable: false, note: "Not readable."))
		} catch {
			sources.append(SourceStatus(id: "biome.screentime", path: biome.screenTimeLocalDirectory().path, available: false, readable: false, note: "Read failed."))
		}

		// Biome remote synced device app usage.
		var remoteSamplesByDevice: [String: [UsageSample]] = [:]
		var remoteRecordCount = 0
		var remoteAvailable = false
		if readingRemoteDevices {
			for device in devices where !device.isLocal {
				do {
					let result = try biome.remoteAppSamples(deviceID: device.id, deviceName: device.name, deviceModel: device.model, in: interval, now: current)
					remoteAvailable = remoteAvailable || result.available
					remoteRecordCount += result.records
					remoteSamplesByDevice[device.id] = result.samples
					if result.available { anyReadable = true }
				} catch let error as LibreScreenTimeError {
					if case .fullDiskAccessRequired(let paths) = error { accessErrors.append(contentsOf: paths) }
				} catch {}
			}
			if !devices.filter({ !$0.isLocal }).isEmpty {
				sources.append(SourceStatus(id: "biome.infocus.remote", path: biome.inFocusRemoteRoot().path, available: true, readable: remoteAvailable, recordCount: remoteRecordCount, note: "Application usage synced from other devices."))
			}
		} else {
			notes.append("Synced devices were not read for this query.")
		}

		// knowledgeC app usage.
		var knowledgeAppSamples: [UsageSample] = []
		var knowledgeAvailable = false
		var knowledgeReadable = false
		var knowledgeRecords = 0
		do {
			knowledgeAvailable = FileManager.default.fileExists(atPath: knowledge.databaseURL.path)
			knowledgeAppSamples = knowledgeAvailable ? try knowledge.appSamples(in: interval) : []
			knowledgeReadable = knowledgeAvailable
			knowledgeRecords = knowledgeAppSamples.count
			if knowledgeReadable { anyReadable = true }
			sources.append(SourceStatus(id: "knowledgec.appUsage", path: knowledge.databaseURL.path, available: knowledgeAvailable, readable: knowledgeReadable, recordCount: knowledgeRecords, note: knowledgeAvailable ? "Fallback application usage." : "Database not found."))
		} catch let error as LibreScreenTimeError {
			knowledgeAvailable = true
			if case .fullDiskAccessRequired(let paths) = error { accessErrors.append(contentsOf: paths) }
			sources.append(SourceStatus(id: "knowledgec.appUsage", path: knowledge.databaseURL.path, available: true, readable: false, note: "Not readable."))
		} catch {
			sources.append(SourceStatus(id: "knowledgec.appUsage", path: knowledge.databaseURL.path, available: false, readable: false, note: "Read failed."))
		}

		// Local Mac application samples: Biome when it has records in the interval, otherwise knowledgeC.
		let biomeLocalInRange = biomeLocalSamples.contains { $0.end > interval.start && $0.start < interval.end }
		if biomeLocalInRange {
			samples.append(contentsOf: biomeLocalSamples)
		} else {
			let localKnowledge = knowledgeAppSamples.filter { $0.deviceID == DeviceInfo.localID }
			if !localKnowledge.isEmpty {
				samples.append(contentsOf: localKnowledge)
				notes.append("Local Mac application usage came from knowledgeC.db because the Biome stream had no records in this range.")
			} else {
				samples.append(contentsOf: biomeLocalSamples)
			}
		}

		// Synced device application samples: Biome remote when present, otherwise knowledgeC rows for that device.
		let remoteDeviceIDs = Set(devices.filter { !$0.isLocal }.map(\.id))
		for device in devices where !device.isLocal {
			let biomeSamples = remoteSamplesByDevice[device.id] ?? []
			let hasBiomeInRange = biomeSamples.contains { $0.end > interval.start && $0.start < interval.end }
			if hasBiomeInRange {
				let enriched = biomeSamples.map { sample -> UsageSample in
					var copy = sample
					copy.deviceName = device.name
					copy.deviceModel = device.model
					return copy
				}
				samples.append(contentsOf: enriched)
			} else {
				let filtered = knowledgeAppSamples.filter { $0.deviceID == device.id }.map { sample -> UsageSample in
					var copy = sample
					copy.deviceName = device.name
					copy.deviceModel = device.model
					return copy
				}
				samples.append(contentsOf: filtered)
			}
		}
		// knowledgeC synced rows for devices that have no Biome folder.
		for sample in knowledgeAppSamples where sample.deviceID != DeviceInfo.localID && !remoteDeviceIDs.contains(sample.deviceID) {
			var copy = sample
			copy.deviceName = "Synced device \(String(sample.deviceID.prefix(8)))"
			samples.append(copy)
		}
		// Enrich local sample names.
		let localName = deviceNames[DeviceInfo.localID]?.name
		for index in samples.indices where samples[index].deviceID == DeviceInfo.localID && samples[index].deviceName == nil {
			samples[index].deviceName = localName
		}

		// Website usage: knowledgeC first, Biome App.WebUsage as fallback.
		var knowledgeWebSamples: [UsageSample] = []
		do {
			knowledgeAvailable = FileManager.default.fileExists(atPath: knowledge.databaseURL.path)
			knowledgeWebSamples = knowledgeAvailable ? try knowledge.webSamples(in: interval) : []
			let inRange = knowledgeWebSamples.contains { $0.end > interval.start && $0.start < interval.end }
			if knowledgeAvailable {
				sources.append(SourceStatus(id: "knowledgec.webUsage", path: knowledge.databaseURL.path, available: true, readable: true, recordCount: knowledgeWebSamples.count, note: "Website usage by domain."))
			}
			if inRange {
				samples.append(contentsOf: knowledgeWebSamples)
			} else {
				if let result = try? biome.webSamples(in: interval, now: current), result.available {
					anyReadable = true
					sources.append(SourceStatus(id: "biome.web", path: biome.webUsageLocalDirectory().path, available: true, readable: true, recordCount: result.records, note: "Fallback website usage."))
					if result.samples.contains(where: { $0.end > interval.start && $0.start < interval.end }) {
						samples.append(contentsOf: result.samples)
						notes.append("Website usage came from Biome App.WebUsage because knowledgeC.db had no records in this range.")
					}
				}
			}
		} catch let error as LibreScreenTimeError {
			if case .fullDiskAccessRequired(let paths) = error { accessErrors.append(contentsOf: paths) }
			sources.append(SourceStatus(id: "knowledgec.webUsage", path: knowledge.databaseURL.path, available: true, readable: false, note: "Not readable."))
			if let result = try? biome.webSamples(in: interval, now: current), result.available {
				anyReadable = true
				samples.append(contentsOf: result.samples)
				sources.append(SourceStatus(id: "biome.web", path: biome.webUsageLocalDirectory().path, available: true, readable: true, recordCount: result.records, note: "Fallback website usage."))
			}
		} catch {
			sources.append(SourceStatus(id: "knowledgec.webUsage", path: knowledge.databaseURL.path, available: false, readable: false, note: "Read failed."))
		}

		if !anyReadable {
			if let deviceError, case .fullDiskAccessRequired(let paths) = deviceError {
				accessErrors.append(contentsOf: paths)
			}
			let missing = MacPermissions.missingRequiredFolders(home: home).map(\.path)
			if !missing.isEmpty {
				throw LibreScreenTimeError.fullDiskAccessRequired(missing)
			}
			let unique = Array(Set(accessErrors)).sorted()
			if !unique.isEmpty {
				throw LibreScreenTimeError.fullDiskAccessRequired(unique)
			}
			if biomeLocalAvailable || knowledgeAvailable {
				throw LibreScreenTimeError.fullDiskAccessRequired(MacPermissions.requiredFolderPaths(home: home))
			}
			throw LibreScreenTimeError.noDataSources
		}
		var names = AppNameCatalog.australianTopApps
		for suggestion in installedApplications() {
			names[suggestion.id] = suggestion.name
		}
		for (id, name) in Self.knownAppNames {
			names[id] = name
		}
		for index in samples.indices {
			if samples[index].deviceName == nil, let device = deviceNames[samples[index].deviceID] {
				samples[index].deviceName = device.name
				samples[index].deviceModel = device.model
			}
			if samples[index].kind == .application, samples[index].name == nil {
				samples[index].name = names[samples[index].identifier] ?? samples[index].identifier
			}
		}
		return Collection(samples: samples, devices: devices, sources: sources, notes: notes)
	}

	public func report(for query: UsageQuery) async throws -> UsageReport {
		let readRemote = query.includeSyncedDevices || !query.deviceIDs.isEmpty
		let collection = try collect(in: DateInterval(start: query.start, end: query.end), readingRemoteDevices: readRemote)
		return UsageAnalytics.report(samples: collection.samples, devices: collection.devices, query: query, sources: collection.sources, notes: collection.notes, generatedAt: now())
	}

	public func devices() async throws -> [DeviceInfo] {
		try applyingAliases(to: try biome.deviceDirectory(now: now()))
	}

	private func applyingAliases(to devices: [DeviceInfo]) -> [DeviceInfo] {
		let aliases = deviceAliases.aliases()
		guard !aliases.isEmpty else { return devices }
		return devices.map { device in
			guard let alias = aliases[device.id] else { return device }
			var copy = device
			copy.name = alias
			return copy
		}
	}

	public func setDeviceAlias(_ name: String?, for deviceID: String) throws {
		try deviceAliases.setAlias(name, for: deviceID)
	}

	public func deviceAlias(for deviceID: String) -> String? {
		deviceAliases.alias(for: deviceID)
	}

	public func status() async -> [SourceStatus] {
		let current = now()
		let interval = DateInterval(start: current.addingTimeInterval(-86_400), end: current)
		do {
			return try collect(in: interval).sources
		} catch let error as LibreScreenTimeError {
			if case .fullDiskAccessRequired(let paths) = error {
				return [SourceStatus(id: "permission", path: paths.joined(separator: ", "), available: true, readable: false, note: "Files & Folders access is required for these folders.")]
			}
			return [SourceStatus(id: "sources", path: home.path, available: false, readable: false, note: error.localizedDescription)]
		} catch {
			return [SourceStatus(id: "sources", path: home.path, available: false, readable: false, note: error.localizedDescription)]
		}
	}

	public func makeSnapshot(in interval: DateInterval) throws -> UsageSnapshotFile {
		let collection = try collect(in: interval)
		return UsageSnapshotFile(generatedAt: now(), samples: collection.samples, devices: collection.devices, sources: collection.sources, notes: collection.notes)
	}

	public func refreshSync() async throws -> SyncRefreshResult {
		let current = now()
		let query = UsageQuery.today(now: current)
		let snapshot = try makeSnapshot(in: DateInterval(start: query.start, end: query.end))
		try SnapshotStore.write(snapshot, to: LibreScreenTimePaths.defaultSnapshotURL())
		return SyncRefreshResult(syncedMacs: 0, message: "Local Screen Time snapshot refreshed with \(snapshot.samples.count) samples.", syncedAt: current)
	}

	public func installedApplications() -> [UsageSuggestion] {
		let fileManager = FileManager.default
		let directories = [
			"/Applications",
			"/Applications/Utilities",
			"/Applications/Setapp",
			"/System/Applications",
			"/System/Applications/Utilities",
			home.appendingPathComponent("Applications").path,
		]
		var seen = Set<String>()
		var suggestions: [UsageSuggestion] = []
		for directory in directories {
			guard let names = try? fileManager.contentsOfDirectory(atPath: directory) else { continue }
			for name in names where name.hasSuffix(".app") {
				let path = (directory as NSString).appendingPathComponent(name)
				guard let bundle = Bundle(path: path), let identifier = bundle.bundleIdentifier, seen.insert(identifier).inserted else { continue }
				let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
					?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
					?? String(name.dropLast(4))
				suggestions.append(UsageSuggestion(id: identifier, name: displayName, detail: bundle.bundleURL.path))
			}
		}
		return suggestions.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	public func suggestions() async -> UsageSuggestions {
		let current = now()
		let deviceList = applyingAliases(to: (try? biome.deviceDirectory(now: current)) ?? [])
		var apps = installedApplications()
		var knownIDs = Set(apps.map { UsageAnalytics.canonicalApplicationIdentifier($0.id) })
		let week = DateInterval(start: current.addingTimeInterval(-7 * 86_400), end: current)
		if let collection = try? collect(in: week, readingRemoteDevices: true) {
			for sample in collection.samples where sample.kind == .application && !BiomeProvider.pseudoBundleIDs.contains(sample.identifier) {
				let canonical = UsageAnalytics.canonicalApplicationIdentifier(sample.identifier)
				guard !knownIDs.contains(canonical) else { continue }
				knownIDs.insert(canonical)
				apps.append(UsageSuggestion(id: canonical, name: sample.name ?? canonical))
			}
		}
		let month = DateInterval(start: current.addingTimeInterval(-30 * 86_400), end: current)
		let domains = (try? knowledge.domainSuggestions(in: month, limit: 150)) ?? []
		return UsageSuggestions(
			devices: deviceList.map { UsageSuggestion(id: $0.id, name: $0.name, detail: $0.platform) },
			applications: apps,
			websites: domains.map { UsageSuggestion(id: $0, name: $0) }
		)
	}
}
#endif
