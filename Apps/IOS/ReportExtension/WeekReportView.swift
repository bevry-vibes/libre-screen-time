import Foundation
import SwiftUI

struct WeekReportView: View {
	let configuration: WeekReportConfiguration

	private let chartHeight: CGFloat = 112

	var body: some View {
		VStack(alignment: .leading, spacing: 16) {
			if configuration.isEmpty {
				VStack(spacing: 10) {
					Image(systemName: "hourglass")
						.font(.system(size: 28, weight: .medium))
						.foregroundStyle(.secondary)
						.frame(width: 56, height: 56)
						.background(Color(.tertiarySystemFill), in: Circle())
					Text("No Screen Time data for this week.")
						.font(.headline)
						.multilineTextAlignment(.center)
					Text("Screen Time data appears after the device records activity.")
						.font(.caption)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
				}
				.frame(maxWidth: .infinity)
				.padding(.vertical, 36)
			} else {
				VStack(alignment: .leading, spacing: 4) {
					Text("Total this week")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
					Text(formatDuration(configuration.totalSeconds))
						.font(.system(size: 40, weight: .bold, design: .rounded))
						.monospacedDigit()
						.lineLimit(1)
						.minimumScaleFactor(0.65)
					Text("Daily average \(formatDuration(configuration.dailyAverageSeconds))")
						.font(.subheadline)
						.foregroundStyle(.secondary)
						.monospacedDigit()
				}
				if !configuration.days.isEmpty {
					Divider()
					dailyChart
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

	private var dailyChart: some View {
		let maximum = max(configuration.days.map(\.seconds).max() ?? 0, 1)
		return VStack(alignment: .leading, spacing: 12) {
			HStack(alignment: .firstTextBaseline, spacing: 8) {
				Text("Daily usage")
					.font(.headline)
				Spacer(minLength: 8)
				HStack(spacing: 6) {
					AverageLine()
						.stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
						.frame(width: 16, height: 2)
					Text("Daily average")
						.font(.caption2)
						.foregroundStyle(.secondary)
				}
				.accessibilityHidden(true)
			}
			VStack(spacing: 8) {
				HStack(alignment: .bottom, spacing: 10) {
					ForEach(configuration.days) { day in
						barColumn(day, maximum: maximum)
					}
				}
				.frame(height: chartHeight, alignment: .bottom)
				.overlay(alignment: .bottom) {
					AverageLine()
						.stroke(Color.secondary.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
						.frame(height: 2)
						.offset(y: -barHeight(for: configuration.dailyAverageSeconds, maximum: maximum))
						.accessibilityHidden(true)
				}
				HStack(spacing: 10) {
					ForEach(configuration.days) { day in
						Text(weekdaySymbol(for: day.date))
							.font(.caption2.weight(.semibold))
							.foregroundStyle(.secondary)
							.frame(maxWidth: .infinity)
							.accessibilityHidden(true)
					}
				}
			}
		}
		.accessibilityElement(children: .contain)
	}

	private func barColumn(_ day: WeekReportDay, maximum: Double) -> some View {
		let height = barHeight(for: day.seconds, maximum: maximum)
		return RoundedRectangle(cornerRadius: 4, style: .continuous)
			.fill(day.seconds > 0 ? ReportPalette.usage : Color(.tertiarySystemFill))
			.frame(maxWidth: .infinity)
			.frame(height: day.seconds > 0 ? height : 3)
			.accessibilityElement(children: .ignore)
			.accessibilityLabel("\(weekdayName(for: day.date)), \(formatDuration(day.seconds))")
	}

	private func barHeight(for seconds: Double, maximum: Double) -> CGFloat {
		guard seconds > 0, maximum > 0 else { return 0 }
		let ratio = min(1, max(0, seconds / maximum))
		return max(6, chartHeight * CGFloat(ratio))
	}

	private func weekdaySymbol(for date: Date) -> String {
		symbol(for: date, from: Calendar.current.veryShortWeekdaySymbols)
	}

	private func weekdayName(for date: Date) -> String {
		symbol(for: date, from: Calendar.current.weekdaySymbols)
	}

	private func symbol(for date: Date, from symbols: [String]) -> String {
		guard !symbols.isEmpty else { return "" }
		let weekday = Calendar.current.component(.weekday, from: date)
		let index = max(0, weekday - 1) % symbols.count
		return symbols[index]
	}
}

private struct AverageLine: Shape {
	func path(in rect: CGRect) -> Path {
		var path = Path()
		path.move(to: CGPoint(x: rect.minX, y: rect.midY))
		path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
		return path
	}
}
