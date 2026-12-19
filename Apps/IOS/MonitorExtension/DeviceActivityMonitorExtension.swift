import DeviceActivity
import Foundation

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
	override func intervalDidStart(for activity: DeviceActivityName) {
		super.intervalDidStart(for: activity)
		if activity == ThresholdLadder.activityName {
			ThresholdLadder.resetToday()
		}
	}

	override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
		super.eventDidReachThreshold(event, activity: activity)
		guard activity == ThresholdLadder.activityName else { return }
		guard let minutes = ThresholdLadder.minutes(fromEventName: event.rawValue) else { return }
		ThresholdLadder.recordReached(minutes: minutes)
	}
}
