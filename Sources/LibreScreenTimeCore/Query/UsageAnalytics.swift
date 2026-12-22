import Foundation

public enum UsageAnalytics {
	public static let websiteFilterNote = "Total screen time counts applications only. Website filters count website usage only. With both filters, website usage inside a selected application is not counted twice."
	public static let maxWebsiteVisitDuration: TimeInterval = 6 * 3600

	public static func normalizeDomainFilter(_ raw: String) -> String {
		var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if let schemeRange = text.range(of: "://") {
			text = String(text[schemeRange.upperBound...])
		}
		if let slash = text.firstIndex(of: "/") { text = String(text[..<slash]) }
		if let query = text.firstIndex(of: "?") { text = String(text[..<query]) }
		if let colon = text.firstIndex(of: ":") { text = String(text[..<colon]) }
		while text.hasSuffix(".") { text.removeLast() }
		if text.hasPrefix("www.") { text.removeFirst(4) }
		return text
	}

	public static func domain(_ domain: String, matchesFilter filter: String) -> Bool {
		let candidate = normalizeDomainFilter(domain)
		let target = normalizeDomainFilter(filter)
		guard !candidate.isEmpty, !target.isEmpty else { return false }
		if candidate == target { return true }
		if target.contains(".") {
			return candidate.hasSuffix("." + target)
		}
		return false
	}

	public static func canonicalApplicationIdentifier(_ identifier: String) -> String {
		switch identifier {
		case "com.apple.mobilesafari": return "com.apple.Safari"
		case "com.apple.mobilemail": return "com.apple.mail"
		case "com.apple.mobilesms": return "com.apple.MobileSMS"
		case "com.apple.mobilecal": return "com.apple.iCal"
		case "com.apple.mobilenotes": return "com.apple.Notes"
		case "com.apple.mobileslideshow": return "com.apple.Photos"
		case "com.apple.mobileaddressbook", "com.apple.MobileAddressBook": return "com.apple.AddressBook"
		case "com.apple.mobileipod", "com.apple.tv": return "com.apple.TV"
		case "com.apple.mobiletimer": return "com.apple.clock"
		default: return identifier
		}
	}

	public static func applicationDisplayName(identifier: String, canonical: String, provided: String?) -> String {
		let trimmed = provided?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		if !trimmed.isEmpty, trimmed != identifier, trimmed != canonical { return trimmed }
		if let name = AppNameCatalog.builtInName(for: identifier) { return name }
		if let name = AppNameCatalog.builtInName(for: canonical) { return name }
		return trimmed.isEmpty ? canonical : trimmed
	}

	public static func application(identifier: String, name: String?, matchesFilter filter: String) -> Bool {
		let target = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		guard !target.isEmpty else { return false }
		if identifier.lowercased() == target { return true }
		if let name, name.lowercased() == target { return true }
		return false
	}

	public static func report(
		samples: [UsageSample],
		devices: [DeviceInfo],
		query: UsageQuery,
		sources: [SourceStatus] = [],
		notes: [String] = [],
		generatedAt: Date = Date()
	) -> UsageReport {
		let appFilters = query.applications.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
		let webFilters = query.websites.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
		let lowerAppFilters = Set(appFilters.map { $0.lowercased() })
		let deviceMap = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })

		func deviceMatches(_ sample: UsageSample) -> Bool {
			if query.deviceIDs.isEmpty {
				if !query.includeSyncedDevices && sample.deviceID != DeviceInfo.localID { return false }
				return true
			}
			for raw in query.deviceIDs {
				let target = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
				if target.isEmpty { continue }
				if target == "local" || target == "this mac" || target == "mac" {
					if sample.deviceID == DeviceInfo.localID { return true }
				}
				if sample.deviceID.lowercased() == target { return true }
				if let name = sample.deviceName?.lowercased(), name == target { return true }
				if let device = deviceMap[sample.deviceID], device.name.lowercased() == target { return true }
			}
			return false
		}

		func appMatches(_ sample: UsageSample) -> Bool {
			let canonical = Self.canonicalApplicationIdentifier(sample.identifier)
			return appFilters.contains {
				application(identifier: canonical, name: sample.name, matchesFilter: $0) || application(identifier: sample.identifier, name: sample.name, matchesFilter: $0)
			}
		}

		func webMatches(_ sample: UsageSample) -> Bool {
			webFilters.contains { domain(sample.identifier, matchesFilter: $0) }
		}

		func browserIsSelectedApp(_ sample: UsageSample) -> Bool {
			guard let browser = sample.browserID?.lowercased() else { return false }
			let canonical = Self.canonicalApplicationIdentifier(browser).lowercased()
			return lowerAppFilters.contains(browser) || lowerAppFilters.contains(canonical)
		}

		func totalSelects(_ sample: UsageSample) -> Bool {
			if appFilters.isEmpty && webFilters.isEmpty {
				return sample.kind == .application
			}
			if webFilters.isEmpty {
				return sample.kind == .application && appMatches(sample)
			}
			if appFilters.isEmpty {
				return sample.kind == .website && webMatches(sample)
			}
			if sample.kind == .application {
				return appMatches(sample)
			}
			return webMatches(sample) && !browserIsSelectedApp(sample)
		}

		var total = 0.0
		var totalEstimate = false
		var appTotals: [String: (name: String, category: String?, seconds: Double, estimate: Bool, deviceSeconds: [String: Double])] = [:]
		var webTotals: [String: (seconds: Double, estimate: Bool, deviceSeconds: [String: Double])] = [:]
		var deviceTotals: [String: (name: String, platform: String, seconds: Double, estimate: Bool)] = [:]
		var anyTotalSelected = false

		for sample in samples {
			let overlapStart = max(sample.start, query.start)
			let overlapEnd = min(sample.end, query.end)
			let seconds = overlapEnd.timeIntervalSince(overlapStart)
			guard seconds > 0 else { continue }
			guard deviceMatches(sample) else { continue }
			let deviceInfo = deviceMap[sample.deviceID]
			let deviceName = deviceInfo?.name ?? sample.deviceName ?? sample.deviceID

			switch sample.kind {
			case .application:
				let includeApp = (appFilters.isEmpty && webFilters.isEmpty) || (!appFilters.isEmpty && appMatches(sample))
				if includeApp {
					let canonical = Self.canonicalApplicationIdentifier(sample.identifier)
					let displayName = Self.applicationDisplayName(identifier: sample.identifier, canonical: canonical, provided: sample.name)
					var entry = appTotals[canonical] ?? (name: displayName, category: sample.category, seconds: 0, estimate: false, deviceSeconds: [:])
					if entry.name == canonical, displayName != canonical { entry.name = displayName }
					if entry.category == nil, let category = sample.category { entry.category = category }
					entry.seconds += seconds
					entry.estimate = entry.estimate || sample.isEstimate
					entry.deviceSeconds[sample.deviceID, default: 0] += seconds
					appTotals[canonical] = entry
				}
			case .website:
				let includeWebsite = (webFilters.isEmpty || webMatches(sample)) && !(!appFilters.isEmpty && !webFilters.isEmpty && browserIsSelectedApp(sample))
				if includeWebsite {
					let key = normalizeDomainFilter(sample.identifier)
					if !key.isEmpty {
						var entry = webTotals[key] ?? (seconds: 0, estimate: false, deviceSeconds: [:])
						entry.seconds += seconds
						entry.estimate = entry.estimate || sample.isEstimate
						entry.deviceSeconds[sample.deviceID, default: 0] += seconds
						webTotals[key] = entry
					}
				}
			}

			guard totalSelects(sample) else { continue }
			anyTotalSelected = true
			total += seconds
			if sample.isEstimate { totalEstimate = true }
			let platform = deviceInfo?.platform ?? (sample.deviceID == DeviceInfo.localID ? "macOS" : "Device")
			var deviceEntry = deviceTotals[sample.deviceID] ?? (name: deviceName, platform: platform, seconds: 0, estimate: false)
			deviceEntry.seconds += seconds
			deviceEntry.estimate = deviceEntry.estimate || sample.isEstimate
			deviceTotals[sample.deviceID] = deviceEntry
		}

		let applications = appTotals.map { key, value in
			UsageItem(identifier: key, name: value.name, category: value.category, seconds: value.seconds, isEstimate: value.estimate, deviceSeconds: value.deviceSeconds)
		}.sorted { lhs, rhs in
			if lhs.seconds != rhs.seconds { return lhs.seconds > rhs.seconds }
			return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
		}

		let websites = webTotals.map { key, value in
			UsageItem(identifier: key, name: key, category: nil, seconds: value.seconds, isEstimate: value.estimate, deviceSeconds: value.deviceSeconds)
		}.sorted { lhs, rhs in
			if lhs.seconds != rhs.seconds { return lhs.seconds > rhs.seconds }
			return lhs.identifier < rhs.identifier
		}

		var deviceUsage: [DeviceUsage] = deviceTotals.map { key, value in
			DeviceUsage(deviceID: key, deviceName: value.name, platform: value.platform, seconds: value.seconds, isEstimate: value.estimate)
		}
		if query.hasDeviceFilter {
			for id in query.deviceIDs {
				let matchedID: String?
				if id.lowercased() == "local" || id.lowercased() == "this mac" || id.lowercased() == "mac" {
					matchedID = DeviceInfo.localID
				} else if let device = devices.first(where: { $0.id.lowercased() == id.lowercased() || $0.name.lowercased() == id.lowercased() }) {
					matchedID = device.id
				} else {
					matchedID = nil
				}
				guard let matchedID, !deviceUsage.contains(where: { $0.deviceID == matchedID }) else { continue }
				let info = deviceMap[matchedID]
				deviceUsage.append(DeviceUsage(deviceID: matchedID, deviceName: info?.name ?? matchedID, platform: info?.platform ?? "Device", seconds: 0, isEstimate: false))
			}
		}
		deviceUsage.sort { lhs, rhs in
			if lhs.deviceID == DeviceInfo.localID && rhs.deviceID != DeviceInfo.localID { return true }
			if rhs.deviceID == DeviceInfo.localID && lhs.deviceID != DeviceInfo.localID { return false }
			if lhs.seconds != rhs.seconds { return lhs.seconds > rhs.seconds }
			return lhs.deviceID < rhs.deviceID
		}

		let certainty = totalEstimate ? "estimate" : "exact"
		var thresholdEvaluation: ThresholdEvaluation?
		if let thresholdSeconds = query.thresholdSeconds {
			thresholdEvaluation = ThresholdEvaluation(
				thresholdSeconds: thresholdSeconds,
				totalSeconds: total,
				exceeded: total > thresholdSeconds,
				certainty: certainty
			)
		}

		var allNotes = notes
		if anyTotalSelected && query.hasContentFilter {
			allNotes.append(websiteFilterNote)
		}
		if query.includeSyncedDevices && query.deviceIDs.isEmpty && deviceUsage.count > 1 {
			allNotes.append("Synced devices are included. Set include_synced to false to use only this device.")
		}

		return UsageReport(
			rangeStart: query.start,
			rangeEnd: query.end,
			generatedAt: generatedAt,
			totalSeconds: total,
			totalIsEstimate: totalEstimate,
			certainty: certainty,
			applications: applications,
			websites: websites,
			devices: deviceUsage,
			filters: UsageReport.AppliedFilters(devices: query.deviceIDs, applications: query.applications, websites: query.websites, includeSyncedDevices: query.includeSyncedDevices),
			threshold: thresholdEvaluation,
			sources: sources,
			notes: dedupe(allNotes)
		)
	}

	public static func dayBuckets(
		samples: [UsageSample],
		devices: [DeviceInfo],
		query: UsageQuery,
		in interval: DateInterval? = nil,
		calendar: Calendar = .current
	) -> [UsageDayBucket] {
		let bounds = interval ?? DateInterval(start: query.start, end: query.end)
		guard bounds.end > bounds.start else { return [] }
		let appFilters = query.applications.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
		let webFilters = query.websites.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
		let lowerAppFilters = Set(appFilters.map { $0.lowercased() })
		let deviceMap = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })
		var buckets: [Date: (seconds: Double, estimate: Bool, deviceSeconds: [String: Double])] = [:]
		var dayCursor = calendar.startOfDay(for: bounds.start)
		let estimatedDays = Int(ceil(bounds.end.timeIntervalSince(bounds.start) / 86_400.0)) + 7
		let dayLimit = min(20_000, max(400, estimatedDays * 2))
		var guardCount = 0
		while dayCursor < bounds.end && guardCount < dayLimit {
			buckets[dayCursor] = (0, false, [:])
			guard let next = calendar.date(byAdding: .day, value: 1, to: dayCursor) else { break }
			dayCursor = next
			guardCount += 1
		}

		func deviceMatches(_ sample: UsageSample) -> Bool {
			if query.deviceIDs.isEmpty {
				if !query.includeSyncedDevices && sample.deviceID != DeviceInfo.localID { return false }
				return true
			}
			for raw in query.deviceIDs {
				let target = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
				if target.isEmpty { continue }
				if target == "local" || target == "this mac" || target == "mac" {
					if sample.deviceID == DeviceInfo.localID { return true }
				}
				if sample.deviceID.lowercased() == target { return true }
				if let name = sample.deviceName?.lowercased(), name == target { return true }
				if let device = deviceMap[sample.deviceID], device.name.lowercased() == target { return true }
			}
			return false
		}

		func appMatches(_ sample: UsageSample) -> Bool {
			let canonical = canonicalApplicationIdentifier(sample.identifier)
			return appFilters.contains {
				application(identifier: canonical, name: sample.name, matchesFilter: $0) || application(identifier: sample.identifier, name: sample.name, matchesFilter: $0)
			}
		}

		func webMatches(_ sample: UsageSample) -> Bool {
			webFilters.contains { domain(sample.identifier, matchesFilter: $0) }
		}

		func browserIsSelectedApp(_ sample: UsageSample) -> Bool {
			guard let browser = sample.browserID?.lowercased() else { return false }
			let canonical = canonicalApplicationIdentifier(browser).lowercased()
			return lowerAppFilters.contains(browser) || lowerAppFilters.contains(canonical)
		}

		func totalSelects(_ sample: UsageSample) -> Bool {
			if appFilters.isEmpty && webFilters.isEmpty {
				return sample.kind == .application
			}
			if webFilters.isEmpty {
				return sample.kind == .application && appMatches(sample)
			}
			if appFilters.isEmpty {
				return sample.kind == .website && webMatches(sample)
			}
			if sample.kind == .application {
				return appMatches(sample)
			}
			return webMatches(sample) && !browserIsSelectedApp(sample)
		}

		for sample in samples {
			let overlapStart = max(sample.start, query.start, bounds.start)
			let overlapEnd = min(sample.end, query.end, bounds.end)
			guard overlapEnd > overlapStart else { continue }
			guard deviceMatches(sample) else { continue }
			guard totalSelects(sample) else { continue }
			var cursor = overlapStart
			while cursor < overlapEnd {
				let dayStart = calendar.startOfDay(for: cursor)
				guard let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) else { break }
				let sliceEnd = min(overlapEnd, nextDay)
				let slice = sliceEnd.timeIntervalSince(cursor)
				if slice > 0 {
					var entry = buckets[dayStart] ?? (0, false, [:])
					entry.seconds += slice
					entry.estimate = entry.estimate || sample.isEstimate
					entry.deviceSeconds[sample.deviceID, default: 0] += slice
					buckets[dayStart] = entry
				}
				if sliceEnd <= cursor { break }
				cursor = sliceEnd
			}
		}

		return buckets.keys.sorted().map { date in
			let entry = buckets[date]!
			return UsageDayBucket(date: date, seconds: entry.seconds, isEstimate: entry.estimate, deviceSeconds: entry.deviceSeconds)
		}
	}

	private static func dedupe(_ values: [String]) -> [String] {
		var seen = Set<String>()
		var result: [String] = []
		for value in values where !value.isEmpty {
			if seen.insert(value).inserted { result.append(value) }
		}
		return result
	}
}
