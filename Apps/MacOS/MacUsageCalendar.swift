import SwiftUI
import LibreScreenTimeCore

struct MacUsageCalendarView: View {
	let monthStart: Date
	let weeks: [UsageCalendarWeekRow]
	let days: [UsageDayBucket]
	let selection: UsageCalendarSelection
	let earliestDay: Date
	let earliestMonthStart: Date
	let latestMonthStart: Date
	let now: Date
	let onSelectDay: (Date) -> Void
	let onSelectWeek: (Date) -> Void
	let onMonthDelta: (Int) -> Void
	let onToday: () -> Void

	private let calendar = Calendar.current
	private let cellHeight: CGFloat = 44
	private let cellSpacing: CGFloat = 4
	private let weekColumnWidth: CGFloat = 48

	private var dayMap: [Date: UsageDayBucket] {
		Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0) })
	}

	private var maxSeconds: Double {
		max(1, days.map(\.seconds).max() ?? 1)
	}

	private var weekTotals: [Date: Double] {
		var totals: [Date: Double] = [:]
		for week in weeks {
			let total = week.days.reduce(0.0) { sum, cell in
				let day = calendar.startOfDay(for: cell.date)
				return sum + (dayMap[day]?.seconds ?? 0)
			}
			totals[week.weekStart] = total
		}
		return totals
	}

	private var maxWeekSeconds: Double {
		max(1, weekTotals.values.max() ?? 1)
	}

	private var todayStart: Date {
		calendar.startOfDay(for: now)
	}

	private func orderedSymbols(_ symbols: [String]) -> [String] {
		guard !symbols.isEmpty else { return [] }
		let offset = max(0, min(6, calendar.firstWeekday - 1))
		return (0..<7).map { symbols[(offset + $0) % symbols.count] }
	}

	private var fullWeekdaySymbols: [String] { orderedSymbols(calendar.weekdaySymbols) }
	private var shortWeekdaySymbols: [String] { orderedSymbols(calendar.shortWeekdaySymbols) }
	private var veryShortWeekdaySymbols: [String] { orderedSymbols(calendar.veryShortWeekdaySymbols) }

	private func weekdayHeaderRow(_ symbols: [String]) -> some View {
		HStack(spacing: cellSpacing) {
			ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
				Text(symbol)
					.font(.caption2.weight(.semibold))
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.fixedSize(horizontal: true, vertical: false)
					.frame(maxWidth: .infinity, minHeight: 18)
			}
		}
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack(alignment: .center, spacing: 8) {
				Text(UsageCalendar.monthLabel(startingAt: monthStart, calendar: calendar))
					.font(.title3.bold())
				if case .month = selection {
					Text("Month totals")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
						.padding(.horizontal, 8)
						.padding(.vertical, 3)
						.background(Color.secondary.opacity(0.12), in: Capsule())
				}
				Spacer()
				Button { onMonthDelta(-1) } label: { Image(systemName: "chevron.left") }
					.buttonStyle(.bordered)
					.controlSize(.small)
					.disabled(monthStart <= earliestMonthStart)
					.help("Previous month")
					.accessibilityLabel("Previous month")
				Button { onMonthDelta(1) } label: { Image(systemName: "chevron.right") }
					.buttonStyle(.bordered)
					.controlSize(.small)
					.disabled(monthStart >= latestMonthStart)
					.help("Next month")
					.accessibilityLabel("Next month")
				Button("Today") { onToday() }
					.buttonStyle(.bordered)
					.controlSize(.small)
					.disabled(monthStart == latestMonthStart && isTodaySelected)
					.help("Show today")
			}
			HStack(spacing: cellSpacing) {
				ViewThatFits(in: .horizontal) {
					Text("Week")
					Text("Wk")
				}
				.font(.caption2.weight(.semibold))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.frame(width: weekColumnWidth, height: 18)
				ViewThatFits(in: .horizontal) {
					weekdayHeaderRow(fullWeekdaySymbols)
					weekdayHeaderRow(shortWeekdaySymbols)
					weekdayHeaderRow(veryShortWeekdaySymbols)
				}
			}
			VStack(spacing: cellSpacing) {
				ForEach(weeks) { week in
					HStack(spacing: cellSpacing) {
						weekButton(week)
						ForEach(week.days) { cell in
							dayButton(cell)
						}
					}
				}
			}
		}
		.padding(14)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
	}

	private var isTodaySelected: Bool {
		guard case .day(let date) = selection else { return false }
		return calendar.isDate(date, inSameDayAs: now)
	}

	private func weekButton(_ week: UsageCalendarWeekRow) -> some View {
		let isSelected = selection.selectedWeekStart.map { calendar.isDate($0, inSameDayAs: week.weekStart) } ?? false
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: week.weekStart, calendar: calendar)
		let disabled = week.weekStart > UsageWeekCalendar.weekStart(for: now, calendar: calendar) || weekEnd <= earliestDay
		let total = weekTotals[week.weekStart] ?? 0
		let ratio = maxWeekSeconds > 0 ? min(1, max(0, total / maxWeekSeconds)) : 0
		let fill = total > 0 ? ScreenTimePalette.heat(ratio: ratio, selected: isSelected) : Color.secondary.opacity(0.08)
		return Button {
			onSelectWeek(week.weekStart)
		} label: {
			VStack(spacing: 1) {
				Text("\(week.weekNumber)")
					.font(.system(size: 12, weight: .bold))
					.monospacedDigit()
					.foregroundStyle(disabled ? Color.secondary.opacity(0.5) : Color.primary)
				Text(total > 0 ? TimeSupport.formatCompactDuration(total) : " ")
					.font(.system(size: 8.5, weight: .semibold))
					.monospacedDigit()
					.foregroundStyle(Color.primary.opacity(disabled ? 0.5 : 0.82))
					.lineLimit(1)
					.minimumScaleFactor(0.6)
			}
			.frame(width: weekColumnWidth, height: cellHeight)
			.background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
			.overlay {
				if isSelected {
					RoundedRectangle(cornerRadius: 8, style: .continuous)
						.stroke(Color.accentColor, lineWidth: 2)
				}
			}
		}
		.buttonStyle(.plain)
		.focusEffectDisabled()
		.disabled(disabled)
		.help("Week \(week.weekNumber) · \(UsageWeekCalendar.rangeLabel(startingAt: week.weekStart, calendar: calendar)) · \(TimeSupport.formatDuration(total))")
		.accessibilityLabel("Week \(week.weekNumber), \(UsageWeekCalendar.rangeLabel(startingAt: week.weekStart, calendar: calendar)), \(TimeSupport.formatDuration(total))")
	}

	private func dayButton(_ cell: UsageCalendarCell) -> some View {
		let day = calendar.startOfDay(for: cell.date)
		let isSelected = selection.selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
		let isToday = calendar.isDate(day, inSameDayAs: now)
		let disabled = day > todayStart || day < earliestDay
		let bucket = dayMap[day]
		let seconds = bucket?.seconds ?? 0
		let ratio = maxSeconds > 0 ? min(1, max(0, seconds / maxSeconds)) : 0
		let fill = heatColor(ratio: ratio, seconds: seconds, selected: isSelected)
		let dayNumber = calendar.component(.day, from: day)
		let durationText = seconds > 0 ? TimeSupport.formatCompactDuration(seconds) : " "
		let tooltip = "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))): \(TimeSupport.formatDuration(seconds))"
		return Button {
			onSelectDay(day)
		} label: {
			VStack(spacing: 1) {
				Text("\(dayNumber)")
					.font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium))
					.monospacedDigit()
					.foregroundStyle(cell.inMonth ? Color.primary : Color.secondary)
				Text(durationText)
					.font(.system(size: 8, weight: .medium))
					.monospacedDigit()
					.foregroundStyle(Color.primary.opacity(cell.inMonth ? 0.82 : 0.5))
					.lineLimit(1)
					.minimumScaleFactor(0.7)
			}
			.frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
			.background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
			.overlay {
				if isSelected {
					RoundedRectangle(cornerRadius: 8, style: .continuous)
						.stroke(Color.accentColor, lineWidth: 2)
				}
			}
			.opacity(cell.inMonth ? 1 : 0.4)
		}
		.buttonStyle(.plain)
		.focusEffectDisabled()
		.disabled(disabled)
		.help(tooltip)
		.accessibilityLabel(tooltip)
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
	}

	private func heatColor(ratio: Double, seconds: Double, selected: Bool) -> Color {
		guard seconds > 0 else {
			return Color.secondary.opacity(selected ? 0.18 : 0.08)
		}
		return ScreenTimePalette.heat(ratio: ratio, selected: selected)
	}
}
