import Foundation
@preconcurrency import DeviceActivity

public enum ThresholdLadder {
	public static let appGroupIdentifier = "group.com.bevry.libre-screen-time"
	public static var activityName: DeviceActivityName { DeviceActivityName("libre-screen-time.daily") }
	public static let stepKey = "ladder.stepMinutes"
	public static let registeredAtKey = "ladder.registeredAt"
	public static let defaultStepMinutes = 5

	public static func sharedDefaults() -> UserDefaults? {
		UserDefaults(suiteName: appGroupIdentifier)
	}

	public static func dayKey(_ date: Date = Date(), calendar: Calendar = .current) -> String {
		let components = calendar.dateComponents([.year, .month, .day], from: date)
		return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
	}

	public static func reachedKey(_ day: String) -> String {
		"ladder.\(day).reachedMinutes"
	}

	public static func eventName(_ minutes: Int) -> DeviceActivityEvent.Name {
		DeviceActivityEvent.Name("threshold.\(minutes)")
	}

	public static func minutes(fromEventName raw: String) -> Int? {
		let prefix = "threshold."
		guard raw.hasPrefix(prefix) else { return nil }
		return Int(raw.dropFirst(prefix.count))
	}

	public static func stepMinutes() -> Int {
		let value = sharedDefaults()?.integer(forKey: stepKey) ?? 0
		return value > 0 ? value : defaultStepMinutes
	}

	public static func isRegistered() -> Bool {
		sharedDefaults()?.object(forKey: registeredAtKey) != nil
	}

	public static func reachedMinutes(for date: Date = Date(), calendar: Calendar = .current) -> Int? {
		guard let defaults = sharedDefaults() else { return nil }
		let key = reachedKey(dayKey(date, calendar: calendar))
		guard defaults.object(forKey: key) != nil else { return nil }
		return defaults.integer(forKey: key)
	}

	public static func recordReached(minutes: Int, date: Date = Date(), calendar: Calendar = .current) {
		guard let defaults = sharedDefaults() else { return }
		let day = dayKey(date, calendar: calendar)
		let key = reachedKey(day)
		let current = defaults.integer(forKey: key)
		if minutes > current {
			defaults.set(minutes, forKey: key)
			defaults.set(Date().timeIntervalSince1970, forKey: "ladder.\(day).updatedAt")
		}
	}

	public static func resetToday(date: Date = Date(), calendar: Calendar = .current) {
		guard let defaults = sharedDefaults() else { return }
		defaults.set(0, forKey: reachedKey(dayKey(date, calendar: calendar)))
	}

	public static func register(stepMinutes: Int = defaultStepMinutes) throws {
		let step = max(1, min(stepMinutes, 60))
		let center = DeviceActivityCenter()
		center.stopMonitoring([activityName])
		let schedule = DeviceActivitySchedule(
			intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
			intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
			repeats: true
		)
		var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
		for minutes in stride(from: step, through: 1439, by: step) {
			events[eventName(minutes)] = DeviceActivityEvent(threshold: DateComponents(minute: minutes), includesPastActivity: true)
		}
		try center.startMonitoring(activityName, during: schedule, events: events)
		let defaults = sharedDefaults()
		defaults?.set(step, forKey: stepKey)
		defaults?.set(Date().timeIntervalSince1970, forKey: registeredAtKey)
		resetToday()
	}

	public static func stop() {
		DeviceActivityCenter().stopMonitoring([activityName])
		sharedDefaults()?.removeObject(forKey: registeredAtKey)
	}
}
