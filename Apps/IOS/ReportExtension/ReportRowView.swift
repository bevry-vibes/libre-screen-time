import Foundation
import SwiftUI

struct ReportRowView: View {
	let row: ReportRow
	let maximum: Double

	var body: some View {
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
						.fill(ReportPalette.usage)
						.frame(width: max(4, geometry.size.width * CGFloat(maximum > 0 ? row.seconds / maximum : 0)))
				}
			}
			.frame(height: 8)
		}
		.accessibilityElement(children: .combine)
		.accessibilityLabel("\(row.name), \(formatDuration(row.seconds))")
	}
}

struct ReportSectionView: View {
	let title: String
	let rows: [ReportRow]

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text(title)
				.font(.headline)
			ForEach(rows) { row in
				ReportRowView(row: row, maximum: rows.first?.seconds ?? 1)
			}
		}
	}
}

func formatDuration(_ seconds: Double) -> String {
	let total = Int(max(0, seconds).rounded())
	let hours = total / 3600
	let minutes = (total % 3600) / 60
	if hours > 0 { return "\(hours)h \(String(format: "%02d", minutes))m" }
	if minutes > 0 { return "\(minutes)m" }
	return "\(total)s"
}

enum ReportPalette {
	static let usage = Color(hue: 0.0, saturation: 0.82, brightness: 0.96)
}
