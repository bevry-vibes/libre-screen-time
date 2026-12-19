@preconcurrency import DeviceActivity
import ExtensionKit
import SwiftUI

@main
struct LibreScreenTimeReportExtension: DeviceActivityReportExtension {
	var body: some DeviceActivityReportScene {
		TodayReportScene()
		WeekReportScene()
	}
}
