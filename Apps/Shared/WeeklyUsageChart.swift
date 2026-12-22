import SwiftUI
import LibreScreenTimeCore

struct WeeklyUsageChart: View {
	let weekStart: Date
	let days: [UsageDayBucket]
	let devices: [DeviceUsage]
	let selectedDeviceIDs: Set<String>?
	let previewDeviceID: String?
	let averageSeconds: Double
	var now: Date = Date()
	var calendar: Calendar = .current
	var height: CGFloat = 180

	private var deviceOrder: [String: Int] {
		Dictionary(uniqueKeysWithValues: devices.enumerated().map { ($0.element.deviceID, $0.offset) })
	}

	private func seconds(for day: UsageDayBucket) -> Double {
		day.seconds(for: selectedDeviceIDs)
	}

	private func segments(for day: UsageDayBucket) -> [(deviceID: String, seconds: Double)] {
		let entries = day.deviceSeconds.filter { entry in
			entry.value > 0 && (selectedDeviceIDs == nil || selectedDeviceIDs?.contains(entry.key) == true)
		}.map { (deviceID: $0.key, seconds: $0.value) }
		return entries.sorted { lhs, rhs in
			let leftOrder = deviceOrder[lhs.deviceID] ?? Int.max
			let rightOrder = deviceOrder[rhs.deviceID] ?? Int.max
			if leftOrder != rightOrder { return leftOrder < rightOrder }
			return lhs.deviceID < rhs.deviceID
		}
	}

	private func segmentOpacity(for deviceID: String) -> Double {
		if selectedDeviceIDs != nil { return 1 }
		guard let previewDeviceID else { return 1 }
		return deviceID == previewDeviceID ? 1 : 0.18
	}

	private func weekdayLabel(for date: Date) -> String {
		let index = calendar.component(.weekday, from: date) - 1
		let symbols = calendar.veryShortWeekdaySymbols
		guard index >= 0 && index < symbols.count else { return "" }
		return symbols[index]
	}

	var body: some View {
		GeometryReader { geometry in
			let spacing: CGFloat = 8
			let labelHeight: CGFloat = 20
			let chartHeight = max(40, geometry.size.height - labelHeight - 10)
			let values = days.map { seconds(for: $0) }
			let maxValue = max(1, values.max() ?? 0, averageSeconds)
			let columnWidth = max(12, (geometry.size.width - spacing * CGFloat(max(0, days.count - 1))) / CGFloat(max(1, days.count)))
			let barWidth = min(34, max(12, columnWidth * 0.5))
			ZStack(alignment: .topLeading) {
				Path { path in
					let ratio = min(1, max(0, averageSeconds / maxValue))
					let y = chartHeight - CGFloat(ratio) * chartHeight
					path.move(to: CGPoint(x: 0, y: y))
					path.addLine(to: CGPoint(x: geometry.size.width, y: y))
				}
				.stroke(Color.secondary.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
				VStack(spacing: 8) {
					HStack(alignment: .bottom, spacing: spacing) {
						ForEach(days) { day in
							dayColumn(day, chartHeight: chartHeight, maxValue: maxValue, barWidth: barWidth)
						}
					}
					.frame(height: chartHeight, alignment: .bottom)
					HStack(spacing: spacing) {
						ForEach(days) { day in
							let isToday = calendar.isDate(day.date, inSameDayAs: now)
							Text(weekdayLabel(for: day.date))
								.font(.caption2.weight(isToday ? .bold : .medium))
								.foregroundStyle(isToday ? Color.accentColor : Color.secondary)
								.frame(maxWidth: .infinity)
						}
					}
					.frame(height: labelHeight)
				}
			}
			.frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
		}
		.frame(height: height)
		.accessibilityElement(children: .ignore)
		.accessibilityLabel("Daily usage from \(UsageWeekCalendar.rangeLabel(startingAt: weekStart, calendar: calendar)). Average \(TimeSupport.formatDuration(averageSeconds)).")
	}

	private func dayColumn(_ day: UsageDayBucket, chartHeight: CGFloat, maxValue: Double, barWidth: CGFloat) -> some View {
		let value = seconds(for: day)
		let fraction = value > 0 ? CGFloat(min(1, value / maxValue)) : 0
		let barHeight = value > 0 ? max(2, chartHeight * fraction) : 0
		return VStack(spacing: 0) {
			Spacer(minLength: 0)
			barView(day: day, value: value, barHeight: barHeight, barWidth: barWidth)
		}
		.frame(maxWidth: .infinity, minHeight: chartHeight, maxHeight: chartHeight, alignment: .bottom)
		.accessibilityHidden(true)
	}

	@ViewBuilder
	private func barView(day: UsageDayBucket, value: Double, barHeight: CGFloat, barWidth: CGFloat) -> some View {
		let entries = segments(for: day)
		if value > 0 && !entries.isEmpty {
			VStack(spacing: 0) {
				ForEach(Array(entries.reversed().enumerated()), id: \.offset) { _, segment in
					let fraction = value > 0 ? segment.seconds / value : 0
					Rectangle()
						.fill(DeviceColor.color(for: segment.deviceID))
						.frame(height: max(1, barHeight * CGFloat(fraction)))
						.opacity(segmentOpacity(for: segment.deviceID))
				}
			}
			.frame(width: barWidth, height: barHeight, alignment: .bottom)
			.clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 5))
		} else if value > 0 {
			RoundedRectangle(cornerRadius: 5)
				.fill(ScreenTimePalette.danger)
				.frame(width: barWidth, height: barHeight)
		}
	}
}
