import Foundation

public enum QueryBuilder {
	public static func splitList(_ raw: String?) -> [String] {
		guard let raw else { return [] }
		return raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
	}

	public static func makeQuery(
		date: String? = nil,
		start: String? = nil,
		end: String? = nil,
		devices: [String] = [],
		applications: [String] = [],
		websites: [String] = [],
		includeSynced: Bool = true,
		thresholdSeconds: Double? = nil,
		now: Date = Date(),
		calendar: Calendar = .current
	) throws -> UsageQuery {
		let range = try TimeSupport.parseDateRange(date: date, start: start, end: end, now: now, calendar: calendar)
		return UsageQuery(
			start: range.start,
			end: range.end,
			deviceIDs: devices,
			applications: applications,
			websites: websites,
			includeSyncedDevices: includeSynced,
			thresholdSeconds: thresholdSeconds
		)
	}

	public static func parseThreshold(minutes: String? = nil, hours: String? = nil, seconds: String? = nil, over: String? = nil) throws -> Double? {
		if let over {
			guard let value = TimeSupport.parseDurationText(over) else {
				throw LibreScreenTimeError.invalidQuery("Threshold text must look like 90m, 1h30m, or 3600s.")
			}
			return value
		}
		if let minutes {
			guard let value = Double(minutes) else { throw LibreScreenTimeError.invalidQuery("Minutes must be a number.") }
			return value * 60
		}
		if let hours {
			guard let value = Double(hours) else { throw LibreScreenTimeError.invalidQuery("Hours must be a number.") }
			return value * 3600
		}
		if let seconds {
			guard let value = Double(seconds) else { throw LibreScreenTimeError.invalidQuery("Seconds must be a number.") }
			return value
		}
		return nil
	}
}
