import Foundation
import UIKit
@preconcurrency import DeviceActivity
@preconcurrency import FamilyControls
@preconcurrency import ManagedSettings
import LibreScreenTimeCore

final class IOSUsageRuntime: UsageReporting, @unchecked Sendable {
	static let shared = IOSUsageRuntime()

	private let snapshotURL: URL? = {
		FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: LibreScreenTimeVersion.appGroupIdentifier)?.appendingPathComponent("snapshot.json")
	}()

	private init() {}

	static let hasFamilyControlsEntitlement: Bool = {
		// A sideload build signed by a free Personal Team has no Family Controls entitlement.
		// Read the embedded provisioning profile so the app can explain the missing capability.
		guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
			let data = try? Data(contentsOf: url),
			let start = data.range(of: Data("<?xml".utf8)),
			let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound..<data.endIndex) else { return false }
		let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
		guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
			let entitlements = plist["Entitlements"] as? [String: Any] else { return false }
		if let value = entitlements["com.apple.developer.family-controls"] as? Bool { return value }
		if let value = entitlements["com.apple.developer.family-controls"] as? Int { return value == 1 }
		return false
	}()

	func bootstrap() {
		if let snapshotURL {
			LibreScreenTimeRuntime.shared.registerSnapshotURL(snapshotURL)
		}
		LibreScreenTimeRuntime.shared.register(self)
	}

	@MainActor static func localDevice() -> DeviceInfo {
		DeviceInfo(id: DeviceInfo.localID, name: UIDevice.current.name, model: UIDevice.current.model, platform: "iOS", isLocal: true)
	}

	func authorizationStatus() async -> AuthorizationStatus {
		guard Self.hasFamilyControlsEntitlement else { return .notDetermined }
		return await MainActor.run { AuthorizationCenter.shared.authorizationStatus }
	}

	func report(for query: UsageQuery) async throws -> UsageReport {
		let device = await Self.localDevice()
		let now = Date()
		let retention = RetentionStore()
		let policy = retention.policy()
		let effectiveQuery: UsageQuery
		if let cutoff = policy.cutoff(now: now, calendar: .current) {
			if query.end <= cutoff {
				return UsageAnalytics.report(samples: [], devices: [], query: query, notes: ["No data is read before the \(policy.title) retention cutoff."], generatedAt: now)
			}
			var adjusted = query
			if adjusted.start < cutoff { adjusted.start = cutoff }
			effectiveQuery = adjusted
		} else {
			effectiveQuery = query
		}
		if Self.hasFamilyControlsEntitlement {
			let status = await authorizationStatus()
			if status == .approvedWithDataAccess, let report = try? await directReport(for: effectiveQuery, device: device) {
				return report
			}
			if status == .approved {
				do {
					return try estimateReport(for: effectiveQuery, device: device, status: status)
				} catch {
					if let synced = syncedMacReport(for: effectiveQuery, policy: policy, now: now) { return synced }
					throw error
				}
			}
		}
		if let synced = syncedMacReport(for: effectiveQuery, policy: policy, now: now) {
			return synced
		}
		if !Self.hasFamilyControlsEntitlement {
			throw LibreScreenTimeError.deviceAccessUnavailable("No Screen Time data is available. This sideload build has no Family Controls entitlement. Open the Mac Sync tab to pair with the Libre Screen Time Mac app and sync encrypted macOS Screen Time data, or sign with a paid Apple Developer Program team using scripts/build-ios.sh --family-controls.")
		}
		return try estimateReport(for: effectiveQuery, device: device, status: await authorizationStatus())
	}

	func refreshSync() async throws -> SyncRefreshResult {
		await MacSyncController.shared.refreshAll()
	}

	private func syncedMacReport(for query: UsageQuery, policy: RetentionPolicy, now: Date) -> UsageReport? {
		guard let combined = SyncedMacStore.shared.combinedSnapshot(policy: policy, now: now, hiddenDeviceIDs: HiddenDeviceStore().hiddenDeviceIDs()) else { return nil }
		let source = SourceStatus(id: "mac.sync", path: SyncedMacStore.shared.url.path, available: true, readable: true, recordCount: combined.samples.count, note: "End-to-end encrypted snapshot synced from paired Macs.")
		return UsageAnalytics.report(samples: combined.samples, devices: combined.devices, query: query, sources: [source] + combined.sources, notes: combined.notes, generatedAt: combined.generatedAt)
	}

	func devices() async throws -> [DeviceInfo] {
		[await Self.localDevice()]
	}

	func status() async -> [SourceStatus] {
		let status = await authorizationStatus()
		let ladderReached = ThresholdLadder.reachedMinutes()
		let snapshotExists = snapshotURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
		let synced = SyncedMacStore.shared.snapshots()
		let syncedSamples = synced.reduce(0) { $0 + $1.payload.snapshot.samples.count }
		let syncSource = SourceStatus(id: "mac.sync", path: SyncedMacStore.shared.url.path, available: !synced.isEmpty, readable: !synced.isEmpty, recordCount: syncedSamples, note: synced.isEmpty ? "No Mac snapshots synced yet." : "Synced \(synced.count) Mac snapshot\(synced.count == 1 ? "" : "s"). Newest \(TimeSupport.iso8601(synced.first?.syncedAt ?? Date())).")
		return [
			syncSource,
			SourceStatus(id: "familycontrols.entitlement", path: "com.apple.developer.family-controls", available: Self.hasFamilyControlsEntitlement, readable: Self.hasFamilyControlsEntitlement, note: Self.hasFamilyControlsEntitlement ? "Present in this build." : "Missing. Free Personal Teams cannot sign Family Controls."),
			SourceStatus(id: "familycontrols.authorization", path: "AuthorizationCenter", available: Self.hasFamilyControlsEntitlement, readable: Self.hasFamilyControlsEntitlement && (status == .approved || status == .approvedWithDataAccess), note: Self.describe(status)),
			SourceStatus(id: "deviceactivity.dataAccess", path: "DeviceActivityData.activityData", available: status == .approvedWithDataAccess, readable: status == .approvedWithDataAccess, note: "Exact values and filters require Data Access. Customer installs reach this status only in the EU."),
			SourceStatus(id: "deviceactivity.thresholdLadder", path: "App Group threshold ladder", available: true, readable: ThresholdLadder.isRegistered(), recordCount: ladderReached, note: ThresholdLadder.isRegistered() ? "Reached \(ladderReached ?? 0) minutes today with a \(ThresholdLadder.stepMinutes())-minute step." : "Threshold monitoring is not enabled."),
			SourceStatus(id: "snapshot", path: snapshotURL?.path ?? "unavailable", available: snapshotExists, readable: snapshotExists, note: snapshotExists ? "Cached snapshot for extensions and intents." : "No snapshot yet."),
		]
	}

	func suggestions() async -> UsageSuggestions {
		let device = await Self.localDevice()
		var apps: [UsageSuggestion] = []
		var websites: [UsageSuggestion] = []
		let status = await authorizationStatus()
		if Self.hasFamilyControlsEntitlement && status == .approvedWithDataAccess {
			if let installed = try? await FamilyActivityData.shared.installedApplications {
				apps = installed.compactMap { application in
					guard let identifier = application.bundleIdentifier else { return nil }
					return UsageSuggestion(id: identifier, name: application.localizedDisplayName ?? identifier)
				}.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
			}
			if let visited = try? await FamilyActivityData.shared.visitedWebDomains {
				websites = visited.compactMap { webDomain in
					guard let domain = webDomain.domain else { return nil }
					let normalized = UsageAnalytics.normalizeDomainFilter(domain)
					return normalized.isEmpty ? nil : UsageSuggestion(id: normalized, name: normalized)
				}
			}
		}
		var deviceSuggestions = [UsageSuggestion(id: device.id, name: device.name, detail: device.platform)]
		if let combined = SyncedMacStore.shared.combinedSnapshot(policy: RetentionStore().policy(), hiddenDeviceIDs: HiddenDeviceStore().hiddenDeviceIDs()) {
			for syncedDevice in combined.devices where !deviceSuggestions.contains(where: { $0.id == syncedDevice.id }) {
				deviceSuggestions.append(UsageSuggestion(id: syncedDevice.id, name: syncedDevice.name, detail: syncedDevice.platform))
			}
			let knownApps = Set(apps.map(\.id))
			for suggestion in Dictionary(grouping: combined.samples.filter { $0.kind == .application }, by: { $0.identifier }).map({ UsageSuggestion(id: $0.key, name: $0.value.compactMap(\.name).first ?? $0.key) }) where !knownApps.contains(suggestion.id) {
				apps.append(suggestion)
			}
			let knownSites = Set(websites.map(\.id))
			for sample in combined.samples where sample.kind == .website {
				let domain = UsageAnalytics.normalizeDomainFilter(sample.identifier)
				if !domain.isEmpty && !knownSites.contains(domain) {
					websites.append(UsageSuggestion(id: domain, name: domain))
				}
			}
		}
		return UsageSuggestions(
			devices: deviceSuggestions,
			applications: apps,
			websites: websites
		)
	}

	static func describe(_ status: AuthorizationStatus) -> String {
		switch status {
		case .notDetermined: return "Not determined."
		case .denied: return "Denied."
		case .approved: return "Approved."
		case .approvedWithDataAccess: return "Approved with data access."
		@unknown default: return "Unknown."
		}
	}

	func refreshSnapshot() async {
		guard Self.hasFamilyControlsEntitlement else { return }
		let now = Date()
		let query = UsageQuery.today(now: now)
		if let cutoff = RetentionStore().policy().cutoff(now: now), query.end <= cutoff { return }
		let device = await Self.localDevice()
		let status = await authorizationStatus()
		if status == .approvedWithDataAccess, let report = try? await directReport(for: query, device: device) {
			_ = report
			return
		}
		if status == .approved {
			_ = try? estimateReport(for: query, device: device, status: status)
		}
	}

	private func directReport(for query: UsageQuery, device: DeviceInfo) async throws -> UsageReport {
		let interval = DateInterval(start: query.start, end: query.end)
		let samples = try await fetchDirectSamples(in: interval, device: device)
		let sources = [SourceStatus(id: "deviceactivity.dataAccess", path: "DeviceActivityData.activityData", available: true, readable: true, recordCount: samples.count, note: "Exact values from Family Controls data access.")]
		let report = UsageAnalytics.report(samples: samples, devices: [device], query: query, sources: sources, notes: ["Exact values from iOS DeviceActivity data access."])
		if query.start >= Calendar.current.startOfDay(for: Date()) {
			writeSnapshot(samples: samples, device: device, sources: sources, notes: [])
		}
		return report
	}

	private func fetchDirectSamples(in interval: DateInterval, device: DeviceInfo) async throws -> [UsageSample] {
		let segment: DeviceActivityFilter.SegmentInterval = interval.duration > 2 * 86_400 ? .daily(during: interval) : .hourly(during: interval)
		let filter = DeviceActivityFilter(segment: segment)
		do {
			return try await collectSamples(filter: filter, policy: .cached, device: device)
		} catch {
			return try await collectSamples(filter: filter, policy: .live, device: device)
		}
	}

	private func collectSamples(filter: DeviceActivityFilter, policy: DeviceActivityData.Policy, device: DeviceInfo) async throws -> [UsageSample] {
		var samples: [UsageSample] = []
		for try await data in DeviceActivityData.activityData(filteredBy: filter, using: policy) {
			let deviceName = data.device.name ?? device.name
			for await segment in data.activitySegments {
				let segmentStart = segment.dateInterval.start
				let segmentLength = max(0, segment.dateInterval.duration)
				for await category in segment.categories {
					let categoryName = category.category.localizedDisplayName
					for await app in category.applications {
						let identifier = app.application.bundleIdentifier ?? app.application.localizedDisplayName ?? "unknown"
						let name = app.application.localizedDisplayName ?? identifier
						let duration = min(app.totalActivityDuration, segmentLength)
						guard duration > 0 else { continue }
						samples.append(UsageSample(kind: .application, identifier: identifier, name: name, category: categoryName, deviceID: DeviceInfo.localID, deviceName: deviceName, deviceModel: device.model, start: segmentStart, end: segmentStart.addingTimeInterval(duration), source: "deviceactivity.dataAccess"))
					}
					for await web in category.webDomains {
						guard let rawDomain = web.webDomain.domain else { continue }
						let domain = UsageAnalytics.normalizeDomainFilter(rawDomain)
						let duration = min(web.totalActivityDuration, segmentLength)
						guard duration > 0, !domain.isEmpty else { continue }
						samples.append(UsageSample(kind: .website, identifier: domain, name: domain, category: categoryName, browserID: "com.apple.mobilesafari", deviceID: DeviceInfo.localID, deviceName: deviceName, deviceModel: device.model, start: segmentStart, end: segmentStart.addingTimeInterval(duration), source: "deviceactivity.dataAccess"))
					}
				}
			}
		}
		return samples
	}

	private func estimateReport(for query: UsageQuery, device: DeviceInfo, status: AuthorizationStatus) throws -> UsageReport {
		if query.hasContentFilter {
			throw LibreScreenTimeError.deviceAccessUnavailable("Application and website filters on this iPhone need iOS 27 Data Access (.approvedWithDataAccess). Apple limits data access for customer installs to the EU. Without it, use the report in the app and all-application threshold checks.")
		}
		if query.hasDeviceFilter {
			let allowed = query.deviceIDs.allSatisfy { value in
				let lower = value.lowercased()
				return lower == "local" || lower == "this iphone" || lower == "iphone" || lower == device.name.lowercased()
			}
			if !allowed {
				throw LibreScreenTimeError.deviceAccessUnavailable("This iPhone can only report its own usage.")
			}
		}
		guard status == .approved || status == .approvedWithDataAccess else {
			throw LibreScreenTimeError.deviceAccessUnavailable("Screen Time access is not authorized. Open the Libre Screen Time app and allow Screen Time access.")
		}
		guard ThresholdLadder.isRegistered() else {
			throw LibreScreenTimeError.deviceAccessUnavailable("Threshold monitoring is not enabled. Open the Libre Screen Time app, open Settings, and enable threshold monitoring.")
		}
		let step = ThresholdLadder.stepMinutes()
		let reached = ThresholdLadder.reachedMinutes(for: query.start) ?? 0
		let estimatedSeconds = Double(reached) * 60 + Double(step * 60) / 2
		let start = query.start
		let sample = UsageSample(kind: .application, identifier: "all", name: "All applications", deviceID: DeviceInfo.localID, deviceName: device.name, deviceModel: device.model, start: start, end: start.addingTimeInterval(estimatedSeconds), source: "deviceactivity.thresholdEstimate", isEstimate: true)
		let source = SourceStatus(id: "deviceactivity.thresholdLadder", path: "App Group threshold ladder", available: true, readable: true, recordCount: reached, note: "Threshold callbacks reached \(reached) minutes with a \(step)-minute step.")
		let note = "Exact per-application data is not available to app extensions on this device. This total is an estimate from DeviceActivity threshold callbacks: usage is at least \(reached) minutes and less than \(reached + step) minutes. Enable Data Access (EU, iOS 27) for exact values and filters."
		let report = UsageAnalytics.report(samples: [sample], devices: [device], query: query, sources: [source], notes: [note])
		writeSnapshot(samples: [sample], device: device, sources: [source], notes: [note])
		return report
	}

	private func writeSnapshot(samples: [UsageSample], device: DeviceInfo, sources: [SourceStatus], notes: [String]) {
		guard let snapshotURL else { return }
		let snapshot = UsageSnapshotFile(generatedAt: Date(), samples: samples, devices: [device], sources: sources, notes: notes)
		try? SnapshotStore.write(snapshot, to: snapshotURL)
	}
}
