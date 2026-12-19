import SwiftUI

struct TodayReportView: View {
	let configuration: TodayReportConfiguration

	var body: some View {
		VStack(alignment: .leading, spacing: 16) {
			if configuration.isEmpty {
				VStack(spacing: 10) {
					Image(systemName: "hourglass")
						.font(.system(size: 28, weight: .medium))
						.foregroundStyle(.secondary)
						.frame(width: 56, height: 56)
						.background(Color(.tertiarySystemFill), in: Circle())
					Text("No Screen Time data yet today.")
						.font(.headline)
					Text("Screen Time data appears after the device records activity.")
						.font(.caption)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
				}
				.frame(maxWidth: .infinity)
				.padding(.vertical, 36)
			} else {
				VStack(alignment: .leading, spacing: 4) {
					Text("Total today")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						Text(formatDuration(configuration.totalSeconds))
							.font(.system(size: 40, weight: .bold, design: .rounded))
							.monospacedDigit()
							.lineLimit(1)
							.minimumScaleFactor(0.65)
						if let deviceName = configuration.deviceName {
							Text(deviceName)
								.font(.caption)
								.foregroundStyle(.secondary)
								.lineLimit(1)
						}
					}
				}
				if !configuration.applications.isEmpty {
					Divider()
					ReportSectionView(title: "Applications", rows: configuration.applications)
				}
				if !configuration.websites.isEmpty {
					Divider()
					ReportSectionView(title: "Websites", rows: configuration.websites)
				}
				HStack(alignment: .top, spacing: 8) {
					Image(systemName: "lock.shield")
						.font(.caption)
						.foregroundStyle(.secondary)
						.frame(width: 16)
					Text("This report stays on this iPhone.")
						.font(.caption2)
						.foregroundStyle(.secondary)
				}
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
