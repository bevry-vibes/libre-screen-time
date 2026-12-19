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
					VStack(alignment: .leading, spacing: 12) {
						Text("Applications")
							.font(.headline)
						ForEach(configuration.applications) { row in
							rowView(row, maximum: configuration.applications.first?.seconds ?? 1)
						}
					}
				}
				if !configuration.websites.isEmpty {
					Divider()
					VStack(alignment: .leading, spacing: 12) {
						Text("Websites")
							.font(.headline)
						ForEach(configuration.websites) { row in
							rowView(row, maximum: configuration.websites.first?.seconds ?? 1)
						}
					}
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

	private func rowView(_ row: ReportRow, maximum: Double) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				Text(row.name)
					.font(.subheadline.weight(.medium))
					.lineLimit(1)
				Spacer(minLength: 8)
				Text(formatDuration(row.seconds))
					.font(.subheadline.weight(.semibold))
					.monospacedDigit()
					.lineLimit(1)
					.layoutPriority(1)
			}
			GeometryReader { geometry in
				ZStack(alignment: .leading) {
					RoundedRectangle(cornerRadius: 4).fill(Color(.tertiarySystemFill))
					RoundedRectangle(cornerRadius: 4)
						.fill(Color.accentColor)
						.frame(width: max(4, geometry.size.width * CGFloat(maximum > 0 ? row.seconds / maximum : 0)))
				}
			}
			.frame(height: 8)
		}
		.accessibilityElement(children: .combine)
		.accessibilityLabel("\(row.name), \(formatDuration(row.seconds))")
	}

	private func formatDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		if hours > 0 { return "\(hours)h \(String(format: "%02d", minutes))m" }
		if minutes > 0 { return "\(minutes)m" }
		return "\(total)s"
	}
}
