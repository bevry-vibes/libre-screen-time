import SwiftUI
import LibreScreenTimeCore

struct IOSUsageCalendarView: View {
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
	private let cellHeight: CGFloat = 40
	private let cellSpacing: CGFloat = 4
	private let weekColumnWidth: CGFloat = 42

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
					.font(.system(size: 10, weight: .semibold))
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.fixedSize(horizontal: true, vertical: false)
					.frame(maxWidth: .infinity, minHeight: 16)
			}
		}
	}

	var body: some View {
		IOSCard(padding: 12) {
			VStack(alignment: .leading, spacing: 10) {
				HStack(alignment: .center, spacing: 6) {
					VStack(alignment: .leading, spacing: 2) {
						Text(UsageCalendar.monthLabel(startingAt: monthStart, calendar: calendar))
							.font(.headline)
						selectionSubtitle
					}
					Spacer(minLength: 4)
					Button { onMonthDelta(-1) } label: {
						Image(systemName: "chevron.left")
							.font(.footnote.weight(.semibold))
							.frame(width: 30, height: 30)
					}
					.buttonStyle(.bordered)
					.controlSize(.small)
					.disabled(monthStart <= earliestMonthStart)
					.accessibilityLabel("Previous month")
					Button { onMonthDelta(1) } label: {
						Image(systemName: "chevron.right")
							.font(.footnote.weight(.semibold))
							.frame(width: 30, height: 30)
					}
					.buttonStyle(.bordered)
					.controlSize(.small)
					.disabled(monthStart >= latestMonthStart)
					.accessibilityLabel("Next month")
					Button("Today") { onToday() }
						.font(.caption.weight(.semibold))
						.buttonStyle(.bordered)
						.controlSize(.small)
						.disabled(monthStart == latestMonthStart && isTodaySelected)
				}
				HStack(spacing: cellSpacing) {
					ViewThatFits(in: .horizontal) {
						Text("Week")
						Text("Wk")
					}
					.font(.system(size: 9, weight: .semibold))
					.foregroundStyle(.secondary)
					.lineLimit(1)
					.frame(width: weekColumnWidth, height: 16)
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
		}
	}

	@ViewBuilder
	private var selectionSubtitle: some View {
		switch selection {
		case .month:
			Text("Month totals")
				.font(.caption2.weight(.semibold))
				.foregroundStyle(.secondary)
		case .week(let weekStart):
			Text("Week \(UsageCalendar.weekNumber(for: weekStart, calendar: calendar)) · \(UsageWeekCalendar.rangeLabel(startingAt: weekStart, calendar: calendar))")
				.font(.caption2)
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.minimumScaleFactor(0.75)
		case .day(let date):
			Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
				.font(.caption2)
				.foregroundStyle(.secondary)
		}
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
					.font(.system(size: 10, weight: .bold))
					.monospacedDigit()
					.foregroundStyle(disabled ? Color.secondary.opacity(0.5) : Color.primary)
				Text(total > 0 ? TimeSupport.formatCompactDuration(total) : " ")
					.font(.system(size: 7, weight: .semibold))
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
		.disabled(disabled)
		.accessibilityLabel("Week \(week.weekNumber), \(UsageWeekCalendar.rangeLabel(startingAt: week.weekStart, calendar: calendar)), \(TimeSupport.formatDuration(total))")
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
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
		let label = "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(TimeSupport.formatDuration(seconds))"
		return Button {
			onSelectDay(day)
		} label: {
			VStack(spacing: 1) {
				Text("\(dayNumber)")
					.font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium))
					.monospacedDigit()
					.foregroundStyle(cell.inMonth ? Color.primary : Color.secondary)
				Text(durationText)
					.font(.system(size: 7.5, weight: .medium))
					.monospacedDigit()
					.foregroundStyle(Color.primary.opacity(cell.inMonth ? 0.82 : 0.5))
					.lineLimit(1)
					.minimumScaleFactor(0.65)
			}
			.frame(maxWidth: .infinity, minHeight: cellHeight, maxHeight: cellHeight)
			.background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
			.overlay {
				if isSelected {
					RoundedRectangle(cornerRadius: 8, style: .continuous)
						.stroke(Color.accentColor, lineWidth: 2)
				}
			}
			.opacity(cell.inMonth ? 1 : 0.35)
			.contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
		}
		.buttonStyle(.plain)
		.disabled(disabled)
		.accessibilityLabel(label)
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
	}

	private func heatColor(ratio: Double, seconds: Double, selected: Bool) -> Color {
		guard seconds > 0 else {
			return Color.secondary.opacity(selected ? 0.18 : 0.08)
		}
		return ScreenTimePalette.heat(ratio: ratio, selected: selected)
	}
}
