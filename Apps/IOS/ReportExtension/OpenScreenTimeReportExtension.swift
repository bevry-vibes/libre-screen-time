@preconcurrency import DeviceActivity
import ExtensionKit
import SwiftUI

@main
struct OpenScreenTimeReportExtension: DeviceActivityReportExtension {
	var body: some DeviceActivityReportScene {
		TodayReportScene()
	}
}
