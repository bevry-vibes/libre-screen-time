import Foundation

public enum RetentionPolicy: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
	case unlimited
	case threeMonths
	case oneMonth
	case threeWeeks
	case twoWeeks
	case oneWeek
	case threeDays
	case today

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .unlimited: return "Unlimited"
		case .threeMonths: return "3 months"
		case .oneMonth: return "1 month"
		case .threeWeeks: return "3 weeks"
		case .twoWeeks: return "2 weeks"
		case .oneWeek: return "1 week"
		case .threeDays: return "3 days"
		case .today: return "Today"
		}
	}

	public var detail: String {
		switch self {
		case .unlimited: return "Keep all available history."
		case .threeMonths: return "Keep the last 3 months."
		case .oneMonth: return "Keep the last month."
		case .threeWeeks: return "Keep the last 3 weeks."
		case .twoWeeks: return "Keep the last 2 weeks."
		case .oneWeek: return "Keep the last 7 days, including today."
		case .threeDays: return "Keep today and the previous 2 days."
		case .today: return "Keep today only."
		}
	}

	public func cutoff(now: Date = Date(), calendar: Calendar = .current) -> Date? {
		switch self {
		case .unlimited:
			return nil
		case .today:
			return calendar.startOfDay(for: now)
		case .threeDays:
			return calendar.startOfDay(for: calendar.date(byAdding: .day, value: -2, to: now) ?? now)
		case .oneWeek:
			return calendar.startOfDay(for: calendar.date(byAdding: .day, value: -6, to: now) ?? now)
		case .twoWeeks:
			return calendar.startOfDay(for: calendar.date(byAdding: .day, value: -13, to: now) ?? now)
		case .threeWeeks:
			return calendar.startOfDay(for: calendar.date(byAdding: .day, value: -20, to: now) ?? now)
		case .oneMonth:
			return calendar.startOfDay(for: calendar.date(byAdding: .month, value: -1, to: now) ?? now)
		case .threeMonths:
			return calendar.startOfDay(for: calendar.date(byAdding: .month, value: -3, to: now) ?? now)
		}
	}

	public func includes(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
		guard let cutoff = cutoff(now: now, calendar: calendar) else { return true }
		return date >= cutoff
	}
}

public struct RetentionSetting: Codable, Sendable, Equatable {
	public var policy: RetentionPolicy
	public var updatedAt: Date

	public init(policy: RetentionPolicy = .unlimited, updatedAt: Date = Date(timeIntervalSince1970: 0)) {
		self.policy = policy
		self.updatedAt = updatedAt
	}
}

public final class RetentionStore: @unchecked Sendable {
	public let url: URL
	private let lock = NSLock()
	private let now: @Sendable () -> Date
	private var current: RetentionSetting

	public init(url: URL = LibreScreenTimePaths.defaultRetentionURL(), now: @escaping @Sendable () -> Date = { Date() }) {
		self.url = url
		self.now = now
		if let data = try? Data(contentsOf: url), let loaded = try? JSONCoding.decoder().decode(RetentionSetting.self, from: data) {
			self.current = loaded
		} else {
			self.current = RetentionSetting()
		}
	}

	public func setting() -> RetentionSetting {
		lock.lock()
		defer { lock.unlock() }
		return current
	}

	public func policy() -> RetentionPolicy {
		setting().policy
	}

	@discardableResult
	public func setPolicy(_ policy: RetentionPolicy, at date: Date? = nil) throws -> RetentionSetting {
		lock.lock()
		defer { lock.unlock() }
		let value = RetentionSetting(policy: policy, updatedAt: date ?? now())
		try Self.write(value, to: url)
		current = value
		return value
	}

	@discardableResult
	public func applySynced(_ remote: RetentionSetting) -> (setting: RetentionSetting, changed: Bool) {
		lock.lock()
		defer { lock.unlock() }
		guard remote.updatedAt > current.updatedAt else {
			return (current, false)
		}
		try? Self.write(remote, to: url)
		current = remote
		return (remote, true)
	}

	private static func write(_ setting: RetentionSetting, to url: URL) throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		let data = try JSONCoding.encode(setting, pretty: true)
		try data.write(to: url, options: [.atomic])
		try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
	}
}
