import SwiftUI

struct TodayReportView: View {
	let configuration: TodayReportConfiguration

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			if configuration.isEmpty {
				VStack(spacing: 6) {
					Image(systemName: "hourglass")
						.font(.largeTitle)
						.foregroundStyle(.secondary)
					Text("No Screen Time data yet today.")
						.font(.headline)
					Text("Screen Time data appears after the device records activity.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.padding(30)
			} else {
				VStack(alignment: .leading, spacing: 2) {
					Text("Total today")
						.font(.caption)
						.foregroundStyle(.secondary)
					Text(formatDuration(configuration.totalSeconds))
						.font(.system(size: 36, weight: .bold, design: .rounded))
						.monospacedDigit()
					if let deviceName = configuration.deviceName {
						Text(deviceName).font(.caption).foregroundStyle(.secondary)
					}
				}
				if !configuration.applications.isEmpty {
					Text("Applications").font(.headline)
					ForEach(configuration.applications) { row in
						rowView(row, maximum: configuration.applications.first?.seconds ?? 1)
					}
				}
				if !configuration.websites.isEmpty {
					Text("Websites").font(.headline)
					ForEach(configuration.websites) { row in
						rowView(row, maximum: configuration.websites.first?.seconds ?? 1)
					}
				}
				Text("This report stays on this iPhone.")
					.font(.caption2)
					.foregroundStyle(.secondary)
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func rowView(_ row: ReportRow, maximum: Double) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack {
				Text(row.name).font(.subheadline).lineLimit(1)
				Spacer()
				Text(formatDuration(row.seconds)).font(.subheadline.monospacedDigit())
			}
			GeometryReader { geometry in
				ZStack(alignment: .leading) {
					RoundedRectangle(cornerRadius: 3).fill(Color(.tertiarySystemFill))
					RoundedRectangle(cornerRadius: 3).fill(Color.accentColor).frame(width: max(4, geometry.size.width * CGFloat(maximum > 0 ? row.seconds / maximum : 0)))
				}
			}
			.frame(height: 5)
		}
	}

	private func formatDuration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		if hours > 0 { return "\(hours)h \(minutes)m" }
		if minutes > 0 { return "\(minutes)m" }
		return "\(total)s"
	}
}
