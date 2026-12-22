#if os(macOS)
import Foundation
import AppKit

public final class MacUsageService: UsageReporting, @unchecked Sendable {
	public let home: URL
	public let now: @Sendable () -> Date
	public let biome: BiomeProvider
	public let knowledge: KnowledgeCProvider
	public let deviceAliases: DeviceAliasStore
	public let retention: RetentionStore
	public let hiddenDevices: HiddenDeviceStore
	public let deviceColors: DeviceColorStore

	public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, now: @escaping @Sendable () -> Date = { Date() }, deviceAliases: DeviceAliasStore? = nil, retention: RetentionStore? = nil, hiddenDevices: HiddenDeviceStore? = nil, deviceColors: DeviceColorStore? = nil) {
		self.home = home
		self.now = now
		self.biome = BiomeProvider(home: home)
		self.knowledge = KnowledgeCProvider(home: home)
		self.deviceAliases = deviceAliases ?? DeviceAliasStore(url: LibreScreenTimePaths.defaultDeviceAliasesURL(home: home))
		self.retention = retention ?? RetentionStore(url: LibreScreenTimePaths.defaultRetentionURL(home: home))
		self.hiddenDevices = hiddenDevices ?? HiddenDeviceStore(url: LibreScreenTimePaths.defaultHiddenDevicesURL(home: home))
		self.deviceColors = deviceColors ?? DeviceColorStore(url: LibreScreenTimePaths.defaultDeviceColorsURL(home: home))
	}

	public struct Collection: Sendable {
		public var samples: [UsageSample]
		public var devices: [DeviceInfo]
		public var sources: [SourceStatus]
		public var notes: [String]
	}


	public func collect(in interval: DateInterval, readingRemoteDevices: Bool = true) throws -> Collection {
		let current = now()
		let calendar = Calendar.current
		let policy = retention.policy()
		let cutoff = policy.cutoff(now: current, calendar: calendar)
		let effectiveStart = max(interval.start, cutoff ?? Date.distantPast)
		var notes: [String] = []
		guard interval.end > interval.start, effectiveStart < interval.end else {
			return Collection(samples: [], devices: [], sources: [], notes: ["No data is read before the \(policy.title) retention cutoff."])
		}
		let fetchInterval = DateInterval(start: effectiveStart, end: interval.end)
		if let cutoff, effectiveStart > interval.start {
			notes.append("History before \(TimeSupport.iso8601(cutoff)) was not read because retention is \(policy.title).")
		}
		var sources: [SourceStatus] = []
		var devices: [DeviceInfo]
		var deviceError: LibreScreenTimeError?
		do {
			devices = applyingAliases(to: try biome.deviceDirectory(now: current))
		} catch let error as LibreScreenTimeError {
			deviceError = error
			let localName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
			devices = applyingAliases(to: [DeviceInfo(id: DeviceInfo.localID, name: localName, model: "Mac", platform: "macOS", isLocal: true)])
		}
		let hiddenIDs = hiddenDevices.hiddenDeviceIDs()
		devices = devices.filter { !hiddenIDs.contains($0.id) }
		let deviceNames = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })

		var samples: [UsageSample] = []
		var accessErrors: [String] = []
		var anyReadable = false

		// Biome local Mac app usage.
		var biomeLocalAvailable = false
		var biomeLocalSamples: [UsageSample] = []
		do {
			let result = try biome.localAppSamples(in: fetchInterval, now: current, deviceName: deviceNames[DeviceInfo.localID]?.name)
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
					let result = try biome.remoteAppSamples(deviceID: device.id, deviceName: device.name, deviceModel: device.model, in: fetchInterval, now: current)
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
			knowledgeAppSamples = knowledgeAvailable ? try knowledge.appSamples(in: fetchInterval) : []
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

		// Local Mac application samples: Biome on days it has records, otherwise knowledgeC for those days.
		let localKnowledge = knowledgeAppSamples.filter { $0.deviceID == DeviceInfo.localID }
		let localSelection = selectPerDay(primary: biomeLocalSamples, fallback: localKnowledge, interval: fetchInterval, calendar: calendar)
		samples.append(contentsOf: localSelection.samples)
		if localSelection.usedFallback {
			notes.append("Local Mac application usage came from knowledgeC.db because the Biome stream had no records in this range.")
		}

		// Synced device application samples: Biome remote on days it has records, otherwise knowledgeC rows for that device.
		let remoteDeviceIDs = Set(devices.filter { !$0.isLocal }.map(\.id))
		for device in devices where !device.isLocal {
			let biomeEnriched = (remoteSamplesByDevice[device.id] ?? []).map { sample -> UsageSample in
				var copy = sample
				copy.deviceName = device.name
				copy.deviceModel = device.model
				return copy
			}
			let knowledgeEnriched = knowledgeAppSamples.filter { $0.deviceID == device.id }.map { sample -> UsageSample in
				var copy = sample
				copy.deviceName = device.name
				copy.deviceModel = device.model
				return copy
			}
			let selection = selectPerDay(primary: biomeEnriched, fallback: knowledgeEnriched, interval: fetchInterval, calendar: calendar)
			samples.append(contentsOf: selection.samples)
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

		// Website usage: knowledgeC on days it has records, Biome App.WebUsage as fallback for missing days.
		var knowledgeWebSamples: [UsageSample] = []
		var knowledgeWebReadable = false
		do {
			knowledgeAvailable = FileManager.default.fileExists(atPath: knowledge.databaseURL.path)
			if knowledgeAvailable {
				knowledgeWebSamples = try knowledge.webSamples(in: fetchInterval)
				knowledgeWebReadable = true
				anyReadable = true
				sources.append(SourceStatus(id: "knowledgec.webUsage", path: knowledge.databaseURL.path, available: true, readable: true, recordCount: knowledgeWebSamples.count, note: "Website usage by domain."))
			}
		} catch let error as LibreScreenTimeError {
			if case .fullDiskAccessRequired(let paths) = error { accessErrors.append(contentsOf: paths) }
			sources.append(SourceStatus(id: "knowledgec.webUsage", path: knowledge.databaseURL.path, available: true, readable: false, note: "Not readable."))
		} catch {
			sources.append(SourceStatus(id: "knowledgec.webUsage", path: knowledge.databaseURL.path, available: false, readable: false, note: "Read failed."))
		}
		var biomeWebSamples: [UsageSample] = []
		if !knowledgeWebReadable || !coversEachDay(knowledgeWebSamples, interval: fetchInterval, calendar: calendar) {
			if let result = try? biome.webSamples(in: fetchInterval, now: current), result.available {
				anyReadable = true
				biomeWebSamples = result.samples
				sources.append(SourceStatus(id: "biome.web", path: biome.webUsageLocalDirectory().path, available: true, readable: true, recordCount: result.records, note: "Fallback website usage."))
			}
		}
		var webSamples: [UsageSample] = []
		if !knowledgeWebSamples.isEmpty || !biomeWebSamples.isEmpty {
			let selection = selectPerDay(primary: knowledgeWebSamples, fallback: biomeWebSamples, interval: fetchInterval, calendar: calendar)
			webSamples = selection.samples
			if selection.usedFallback {
				notes.append("Website usage came from Biome App.WebUsage because knowledgeC.db had no records in this range.")
			}
		}

		samples = samples.compactMap { sample in
			var copy = sample
			copy.start = max(sample.start, fetchInterval.start)
			copy.end = min(sample.end, fetchInterval.end)
			guard copy.end > copy.start else { return nil }
			return copy
		}
		if !webSamples.isEmpty {
			let clipped = clipWebsiteSamples(webSamples, toAppSamples: samples, interval: fetchInterval)
			samples.append(contentsOf: clipped.samples)
			if clipped.clipped {
				notes.append("Website usage was clipped to browser foreground time.")
			}
		}

		samples = samples.filter { !hiddenIDs.contains($0.deviceID) }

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
		names.merge(AppNameCatalog.commonAppNames) { _, new in new }
		for suggestion in installedApplications() {
			names[suggestion.id] = suggestion.name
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

	private func clipWebsiteSamples(_ webSamples: [UsageSample], toAppSamples appSamples: [UsageSample], interval: DateInterval) -> (samples: [UsageSample], clipped: Bool) {
		var rawWindows: [String: [(start: Date, end: Date)]] = [:]
		for sample in appSamples where sample.kind == .application {
			let start = max(sample.start, interval.start)
			let end = min(sample.end, interval.end)
			guard end > start else { continue }
			let key = "\(sample.deviceID)|\(UsageAnalytics.canonicalApplicationIdentifier(sample.identifier))"
			rawWindows[key, default: []].append((start, end))
		}
		var mergedWindows: [String: [(start: Date, end: Date)]] = [:]
		for (key, windows) in rawWindows {
			let sorted = windows.sorted { $0.start < $1.start }
			var merged: [(start: Date, end: Date)] = []
			for window in sorted {
				if let last = merged.last, window.start <= last.end {
					if window.end > last.end {
						merged[merged.count - 1].end = window.end
					}
				} else {
					merged.append(window)
				}
			}
			mergedWindows[key] = merged
		}
		var output: [UsageSample] = []
		var clipped = false
		for web in webSamples {
			let webStart = max(web.start, interval.start)
			let webEnd = min(web.end, interval.end)
			guard webEnd > webStart else { continue }
			let browser = web.browserID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			if browser.isEmpty {
				var copy = web
				copy.start = webStart
				copy.end = webEnd
				output.append(copy)
				continue
			}
			let key = "\(web.deviceID)|\(UsageAnalytics.canonicalApplicationIdentifier(browser))"
			let windows = mergedWindows[key] ?? []
			var covered: TimeInterval = 0
			for window in windows {
				let start = max(webStart, window.start)
				let end = min(webEnd, window.end)
				guard end > start else { continue }
				covered += end.timeIntervalSince(start)
				var copy = web
				copy.start = start
				copy.end = end
				output.append(copy)
			}
			if covered + 0.001 < webEnd.timeIntervalSince(webStart) {
				clipped = true
			}
		}
		return (output, clipped)
	}

	private func selectPerDay(primary: [UsageSample], fallback: [UsageSample], interval: DateInterval, calendar: Calendar) -> (samples: [UsageSample], usedFallback: Bool) {
		var result: [UsageSample] = []
		var seen = Set<String>()
		var usedFallback = false
		var day = calendar.startOfDay(for: interval.start)
		while day < interval.end {
			let next = calendar.date(byAdding: .day, value: 1, to: day) ?? interval.end
			let dayEnd = min(next, interval.end)
			let primarySamples = primary.filter { $0.end > day && $0.start < dayEnd }
			let chosen: [UsageSample]
			if !primarySamples.isEmpty {
				chosen = primarySamples
			} else {
				let fallbackSamples = fallback.filter { $0.end > day && $0.start < dayEnd }
				chosen = fallbackSamples
				if !fallbackSamples.isEmpty { usedFallback = true }
			}
			for sample in chosen {
				let key = "\(sample.kind.rawValue)|\(sample.identifier)|\(sample.start.timeIntervalSince1970)|\(sample.end.timeIntervalSince1970)|\(sample.deviceID)"
				if seen.insert(key).inserted {
					result.append(sample)
				}
			}
			day = next
		}
		return (result, usedFallback)
	}

	private func coversEachDay(_ samples: [UsageSample], interval: DateInterval, calendar: Calendar) -> Bool {
		guard !samples.isEmpty else { return false }
		var day = calendar.startOfDay(for: interval.start)
		while day < interval.end {
			let next = calendar.date(byAdding: .day, value: 1, to: day) ?? interval.end
			let dayEnd = min(next, interval.end)
			let covered = samples.contains { $0.end > day && $0.start < dayEnd }
			if !covered { return false }
			day = next
		}
		return true
	}

	private func clampedQuery(_ query: UsageQuery, now current: Date) -> (query: UsageQuery, note: String?) {
		let policy = retention.policy()
		guard let cutoff = policy.cutoff(now: current, calendar: .current), query.start < cutoff else {
			return (query, nil)
		}
		var adjusted = query
		adjusted.start = cutoff
		return (adjusted, "History before \(TimeSupport.iso8601(cutoff)) was not read because retention is \(policy.title).")
	}

	public func report(for query: UsageQuery) async throws -> UsageReport {
		let current = now()
		let clamped = clampedQuery(query, now: current)
		let readRemote = clamped.query.includeSyncedDevices || !clamped.query.deviceIDs.isEmpty
		let collection = try collect(in: DateInterval(start: clamped.query.start, end: clamped.query.end), readingRemoteDevices: readRemote)
		var notes = collection.notes
		if let note = clamped.note, !notes.contains(note) { notes.append(note) }
		return UsageAnalytics.report(samples: collection.samples, devices: collection.devices, query: clamped.query, sources: collection.sources, notes: notes, generatedAt: current)
	}

	public func weekReport(for query: UsageQuery, weekStart: Date) async throws -> UsageWeekReport {
		let current = now()
		let clamped = clampedQuery(query, now: current)
		let readRemote = clamped.query.includeSyncedDevices || !clamped.query.deviceIDs.isEmpty
		let collection = try collect(in: DateInterval(start: clamped.query.start, end: clamped.query.end), readingRemoteDevices: readRemote)
		var notes = collection.notes
		if let note = clamped.note, !notes.contains(note) { notes.append(note) }
		return UsageAnalytics.weekReport(samples: collection.samples, devices: collection.devices, query: clamped.query, weekStart: weekStart, sources: collection.sources, notes: notes, generatedAt: current)
	}

	public func weekdayReport(for query: UsageQuery, weekday: Int, earliestDay: Date, latestDay: Date) async throws -> UsageReport {
		let current = now()
		let clamped = clampedQuery(query, now: current)
		let readRemote = clamped.query.includeSyncedDevices || !clamped.query.deviceIDs.isEmpty
		let collection = try collect(in: DateInterval(start: clamped.query.start, end: clamped.query.end), readingRemoteDevices: readRemote)
		var notes = collection.notes
		if let note = clamped.note, !notes.contains(note) { notes.append(note) }
		return UsageAnalytics.weekdayReport(samples: collection.samples, devices: collection.devices, query: clamped.query, weekday: weekday, earliestDay: earliestDay, latestDay: latestDay, sources: collection.sources, notes: notes, generatedAt: current)
	}

	public func monthReport(for query: UsageQuery, monthStart: Date) async throws -> UsageMonthReport {
		let current = now()
		let clamped = clampedQuery(query, now: current)
		let readRemote = clamped.query.includeSyncedDevices || !clamped.query.deviceIDs.isEmpty
		let weeks = UsageCalendar.weeks(forMonthStartingAt: monthStart, calendar: .current)
		let calendarStart = weeks.first?.weekStart ?? clamped.query.start
		let calendarEnd = UsageWeekCalendar.weekEnd(startingAt: weeks.last?.weekStart ?? monthStart, calendar: .current)
		let collection = try collect(in: DateInterval(start: calendarStart, end: max(calendarEnd, clamped.query.end)), readingRemoteDevices: readRemote)
		var notes = collection.notes
		if let note = clamped.note, !notes.contains(note) { notes.append(note) }
		return UsageAnalytics.monthReport(samples: collection.samples, devices: collection.devices, query: clamped.query, monthStart: monthStart, sources: collection.sources, notes: notes, generatedAt: current)
	}

	public func calendarTimeline(now current: Date? = nil) async throws -> UsageCalendarTimeline {
		let currentTime = current ?? now()
		let calendar = Calendar.current
		let todayStart = calendar.startOfDay(for: currentTime)
		let cutoff = retention.policy().cutoff(now: currentTime, calendar: calendar)
		let oldest = oldestRetainedDay(now: currentTime)
		let rawEarliest: Date
		if let oldest {
			rawEarliest = cutoff.map { max(oldest, $0) } ?? oldest
		} else if let cutoff {
			rawEarliest = cutoff
		} else {
			rawEarliest = todayStart
		}
		let metadataEarliestDay = min(calendar.startOfDay(for: rawEarliest), todayStart)
		let metadataEarliestMonth = UsageCalendar.monthStart(for: metadataEarliestDay, calendar: calendar)
		let latestMonth = UsageCalendar.monthStart(for: currentTime, calendar: calendar)
		let metadataWeeks = UsageCalendar.timelineWeeks(from: metadataEarliestMonth, through: latestMonth, calendar: calendar)
		let metadataStart = metadataWeeks.first?.weekStart ?? metadataEarliestMonth
		let calendarEnd = metadataWeeks.last.map { UsageWeekCalendar.weekEnd(startingAt: $0.weekStart, calendar: calendar) } ?? UsageWeekCalendar.weekEnd(startingAt: latestMonth, calendar: calendar)
		let collection = try collect(in: DateInterval(start: metadataStart, end: calendarEnd), readingRemoteDevices: true)
		let actualEarliestDay = collection.samples.map(\.start).min().map { calendar.startOfDay(for: $0) } ?? todayStart
		let earliestDay = min(actualEarliestDay, todayStart)
		let calendarStart = UsageWeekCalendar.weekStart(for: earliestDay, calendar: calendar)
		let query = UsageQuery(start: calendarStart, end: max(currentTime, calendarStart))
		return UsageAnalytics.calendarTimeline(
			samples: collection.samples,
			devices: collection.devices,
			query: query,
			earliestDay: earliestDay,
			latestDay: todayStart,
			sources: collection.sources,
			notes: collection.notes,
			generatedAt: currentTime,
			calendar: calendar
		)
	}

	public func oldestRetainedDay(now current: Date? = nil) -> Date? {
		let current = current ?? now()
		let calendar = Calendar.current
		let cutoff = retention.policy().cutoff(now: current, calendar: calendar)
		var candidates: [Date] = []
		if let knowledgeOldest = try? knowledge.oldestUsageDate() {
			candidates.append(knowledgeOldest)
		}
		if let biomeOldest = biome.oldestDataDate() {
			candidates.append(biomeOldest)
		}
		let oldest = candidates.min()
		if let cutoff {
			return max(oldest ?? cutoff, cutoff)
		}
		return oldest
	}

	public func allDevices() async throws -> [DeviceInfo] {
		applyingAliases(to: try biome.deviceDirectory(now: now()))
	}

	public func devices() async throws -> [DeviceInfo] {
		let hidden = hiddenDevices.hiddenDeviceIDs()
		return try await allDevices().filter { !hidden.contains($0.id) }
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
				let candidates = [
					bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
					bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
					String(name.dropLast(4))
				].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
				let displayName = AppNameCatalog.builtInName(for: identifier) ?? candidates.first ?? String(name.dropLast(4))
				suggestions.append(UsageSuggestion(id: identifier, name: displayName, detail: bundle.bundleURL.path))
			}
		}
		return suggestions.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
	}

	public func suggestions() async -> UsageSuggestions {
		let current = now()
		let cutoff = retention.policy().cutoff(now: current)
		let hidden = hiddenDevices.hiddenDeviceIDs()
		let deviceList = applyingAliases(to: (try? biome.deviceDirectory(now: current)) ?? []).filter { !hidden.contains($0.id) }
		var apps = installedApplications()
		var knownIDs = Set(apps.map { UsageAnalytics.canonicalApplicationIdentifier($0.id) })
		let weekStart = max(current.addingTimeInterval(-7 * 86_400), cutoff ?? Date.distantPast)
		let week = DateInterval(start: weekStart, end: current)
		if week.start < week.end, let collection = try? collect(in: week, readingRemoteDevices: true) {
			for sample in collection.samples where sample.kind == .application && !BiomeProvider.pseudoBundleIDs.contains(sample.identifier) {
				let canonical = UsageAnalytics.canonicalApplicationIdentifier(sample.identifier)
				guard !knownIDs.contains(canonical) else { continue }
				knownIDs.insert(canonical)
				apps.append(UsageSuggestion(id: canonical, name: sample.name ?? canonical))
			}
		}
		let monthStart = max(current.addingTimeInterval(-30 * 86_400), cutoff ?? Date.distantPast)
		let month = DateInterval(start: monthStart, end: current)
		let domains = (month.start < month.end ? ((try? knowledge.domainSuggestions(in: month, limit: 150)) ?? []) : [])
		return UsageSuggestions(
			devices: deviceList.map { UsageSuggestion(id: $0.id, name: $0.name, detail: $0.platform) },
			applications: apps,
			websites: domains.map { UsageSuggestion(id: $0, name: $0) }
		)
	}
}
#endif
