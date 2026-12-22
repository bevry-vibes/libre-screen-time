import Foundation

public enum TimeSupport {
	public static let coreDataOffset: TimeInterval = 978_307_200

	public static func date(coreData seconds: Double) -> Date {
		Date(timeIntervalSinceReferenceDate: seconds)
	}

	public static func coreData(_ date: Date) -> Double {
		date.timeIntervalSinceReferenceDate
	}

	public static func unix(_ date: Date) -> Double {
		date.timeIntervalSince1970
	}

	public static func dayRange(for date: Date, calendar: Calendar = .current) -> DateInterval {
		let start = calendar.startOfDay(for: date)
		let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
		return DateInterval(start: start, end: end)
	}

	public static func parseDateOnly(_ text: String, calendar: Calendar = .current) -> Date? {
		let parts = text.split(separator: "-")
		guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
		var components = DateComponents()
		components.year = year
		components.month = month
		components.day = day
		components.hour = 0
		components.minute = 0
		components.second = 0
		guard let date = calendar.date(from: components) else { return nil }
		let check = calendar.dateComponents([.year, .month, .day], from: date)
		guard check.year == year, check.month == month, check.day == day else { return nil }
		return date
	}

	public static func parseDateRange(date: String?, start: String?, end: String?, now: Date = Date(), calendar: Calendar = .current) throws -> DateInterval {
		if start != nil || end != nil {
			guard let startText = start, let endText = end else {
				throw LibreScreenTimeError.invalidQuery("Both start and end are required when either is used.")
			}
			guard let startDate = parseTimestamp(startText, calendar: calendar), let endDate = parseTimestamp(endText, calendar: calendar) else {
				throw LibreScreenTimeError.invalidQuery("Timestamps must be ISO 8601 or YYYY-MM-DD.")
			}
			guard endDate > startDate else {
				throw LibreScreenTimeError.invalidQuery("The end time must be after the start time.")
			}
			return DateInterval(start: startDate, end: endDate)
		}
		let dateText = (date ?? "today").lowercased()
		switch dateText {
		case "today":
			return DateInterval(start: calendar.startOfDay(for: now), end: max(now, calendar.startOfDay(for: now)))
		case "yesterday":
			let today = calendar.startOfDay(for: now)
			let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today.addingTimeInterval(-86_400)
			return DateInterval(start: yesterday, end: today)
		default:
			if let day = parseDateOnly(dateText, calendar: calendar) {
				let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
				return DateInterval(start: day, end: end)
			}
			throw LibreScreenTimeError.invalidQuery("Date must be today, yesterday, YYYY-MM-DD, or use start and end timestamps.")
		}
	}

	public static func parseTimestamp(_ text: String, calendar: Calendar = .current) -> Date? {
		if let day = parseDateOnly(text, calendar: calendar) { return day }
		let withFraction = ISO8601DateFormatter()
		withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		if let date = withFraction.date(from: text) { return date }
		let plain = ISO8601DateFormatter()
		plain.formatOptions = [.withInternetDateTime]
		if let date = plain.date(from: text) { return date }
		let localFormatter = DateFormatter()
		localFormatter.locale = Locale(identifier: "en_US_POSIX")
		localFormatter.calendar = calendar
		localFormatter.timeZone = calendar.timeZone
		for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"] {
			localFormatter.dateFormat = format
			if let date = localFormatter.date(from: text) { return date }
		}
		return nil
	}

	public static func iso8601(_ date: Date) -> String {
		let formatter = ISO8601DateFormatter()
		formatter.formatOptions = [.withInternetDateTime]
		formatter.timeZone = TimeZone(secondsFromGMT: 0)
		return formatter.string(from: date)
	}

	public static func formatDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		let secs = total % 60
		if hours > 0 {
			return "\(hours)h \(String(format: "%02d", minutes))m"
		}
		if minutes > 0 {
			return "\(minutes)m \(String(format: "%02d", secs))s"
		}
		return "\(secs)s"
	}

	public static func formatCompactDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		if hours > 0 {
			return minutes > 0 ? "\(hours)h\(minutes)m" : "\(hours)h"
		}
		if minutes > 0 { return "\(minutes)m" }
		return "\(total)s"
	}

	public static func formatClockDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		let secs = total % 60
		return String(format: "%d:%02d:%02d", hours, minutes, secs)
	}

	public static func parseDurationText(_ text: String) -> Double? {
		let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if trimmed.isEmpty { return nil }
		if let plain = Double(trimmed) { return plain * 60 }
		var total: Double = 0
		var number = ""
		var matched = false
		for character in trimmed {
			if character.isNumber || character == "." {
				number.append(character)
			} else if character == " " {
				continue
			} else {
				guard let value = Double(number) else { return nil }
				number = ""
				matched = true
				switch character {
				case "h": total += value * 3600
				case "m": total += value * 60
				case "s": total += value
				default: return nil
				}
			}
		}
		if !number.isEmpty {
			guard let value = Double(number) else { return nil }
			total += value * 60
			matched = true
		}
		return matched ? total : nil
	}
}

public enum JSONCoding {
	public static func encoder(pretty: Bool = true) -> JSONEncoder {
		let encoder = JSONEncoder()
		encoder.dateEncodingStrategy = .iso8601
		encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
		return encoder
	}

	public static func decoder() -> JSONDecoder {
		let decoder = JSONDecoder()
		decoder.dateDecodingStrategy = .iso8601
		return decoder
	}

	public static func encode<T: Encodable>(_ value: T, pretty: Bool = true) throws -> Data {
		try encoder(pretty: pretty).encode(value)
	}

	public static func encodeString<T: Encodable>(_ value: T, pretty: Bool = true) throws -> String {
		String(decoding: try encode(value, pretty: pretty), as: UTF8.self)
	}
}
