import Foundation

public enum UsageCalendarFormatting {
	/// Single dominant unit used by week cells and every iOS day cell: hours when an hour or more, otherwise minutes, otherwise seconds.
	public static func compactCellDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		if hours > 0 { return "\(hours)h" }
		let minutes = (total % 3600) / 60
		if minutes > 0 { return "\(minutes)m" }
		return "\(total)s"
	}

	/// True when any available day cannot show both hours and minutes (zero, exact-hour, or under-hour day), so iOS switches every day cell to the compact single-unit format.
	public static func hasNonDualUnitDay(_ secondsValues: [Double]) -> Bool {
		secondsValues.contains { seconds in
			let total = Int(max(0, seconds).rounded())
			let hours = total / 3600
			let minutes = (total % 3600) / 60
			return hours == 0 || minutes == 0
		}
	}

	/// Full duration used when there is room for both units: always hours and minutes together (for example "1h 0m" and "0h 32m"), or seconds for under-minute totals.
	public static func fullDayDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		if hours > 0 || minutes > 0 {
			return "\(hours)h \(minutes)m"
		}
		return "\(total)s"
	}
}
