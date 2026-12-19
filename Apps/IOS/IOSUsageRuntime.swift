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

	static func localDevice() -> DeviceInfo {
		DeviceInfo(id: DeviceInfo.localID, name: UIDevice.current.name, model: UIDevice.current.model, platform: "iOS", isLocal: true)
	}

	func authorizationStatus() async -> AuthorizationStatus {
		guard Self.hasFamilyControlsEntitlement else { return .notDetermined }
		return await MainActor.run { AuthorizationCenter.shared.authorizationStatus }
	}

	func report(for query: UsageQuery) async throws -> UsageReport {
		guard Self.hasFamilyControlsEntitlement else {
			throw LibreScreenTimeError.deviceAccessUnavailable("Screen Time data is unavailable in this sideload build: the Family Controls entitlement is missing. Apple does not grant Family Controls to free Personal Teams. Use the macOS app for Screen Time on this Mac, or sign with a paid Apple Developer Program team using scripts/build-ios.sh --family-controls.")
		}
		let status = await authorizationStatus()
		let device = Self.localDevice()
		if status == .approvedWithDataAccess {
			if let report = try? await directReport(for: query, device: device) {
				return report
			}
		}
		return try estimateReport(for: query, device: device, status: status)
	}

	func devices() async throws -> [DeviceInfo] {
		[Self.localDevice()]
	}

	func status() async -> [SourceStatus] {
		let status = await authorizationStatus()
		let ladderReached = ThresholdLadder.reachedMinutes()
		let snapshotExists = snapshotURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
		return [
			SourceStatus(id: "familycontrols.entitlement", path: "com.apple.developer.family-controls", available: Self.hasFamilyControlsEntitlement, readable: Self.hasFamilyControlsEntitlement, note: Self.hasFamilyControlsEntitlement ? "Present in this build." : "Missing. Free Personal Teams cannot sign Family Controls."),
			SourceStatus(id: "familycontrols.authorization", path: "AuthorizationCenter", available: Self.hasFamilyControlsEntitlement, readable: Self.hasFamilyControlsEntitlement && (status == .approved || status == .approvedWithDataAccess), note: Self.describe(status)),
			SourceStatus(id: "deviceactivity.dataAccess", path: "DeviceActivityData.activityData", available: status == .approvedWithDataAccess, readable: status == .approvedWithDataAccess, note: "Exact values and filters require Data Access. Customer installs reach this status only in the EU."),
			SourceStatus(id: "deviceactivity.thresholdLadder", path: "App Group threshold ladder", available: true, readable: ThresholdLadder.isRegistered(), recordCount: ladderReached, note: ThresholdLadder.isRegistered() ? "Reached \(ladderReached ?? 0) minutes today with a \(ThresholdLadder.stepMinutes())-minute step." : "Threshold monitoring is not enabled."),
			SourceStatus(id: "snapshot", path: snapshotURL?.path ?? "unavailable", available: snapshotExists, readable: snapshotExists, note: snapshotExists ? "Cached snapshot for extensions and intents." : "No snapshot yet."),
		]
	}

	func suggestions() async -> UsageSuggestions {
		let device = Self.localDevice()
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
		return UsageSuggestions(
			devices: [UsageSuggestion(id: device.id, name: device.name, detail: device.platform)],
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
		let device = Self.localDevice()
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
		writeSnapshot(samples: samples, device: device, sources: sources, notes: [])
		return report
	}

	private func fetchDirectSamples(in interval: DateInterval, device: DeviceInfo) async throws -> [UsageSample] {
		let filter = DeviceActivityFilter(segment: .hourly(during: interval))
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
