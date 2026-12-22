import SwiftUI
import LibreScreenTimeCore

struct IOSUsageCalendarView: View {
	let timeline: UsageCalendarTimeline
	let selection: UsageCalendarSelection
	let monthStart: Date
	let earliestDay: Date
	let now: Date
	let onSelectDay: (Date) -> Void
	let onSelectWeek: (Date, Date) -> Void
	let onSelectMonth: (Date) -> Void
	let onVisibleMonthChange: (Date) -> Void
	let onToday: () -> Void

	@State private var visibleMonthStart: Date?
	@State private var isPositioned = false

	private let calendar = Calendar.current
	private let cellHeight: CGFloat = 40
	private let cellSpacing: CGFloat = 4
	private let monthColumnWidth: CGFloat = 24
	private let monthLetterSize: CGFloat = 8.5
	private let weekColumnWidth: CGFloat = 42
	private let visibleWeekCount: CGFloat = 5
	private let borderMargin: CGFloat = 6

	private struct ScrollMetrics: Equatable {
		var offset: CGFloat
		var visibleHeight: CGFloat
	}

	private var viewportHeight: CGFloat {
		visibleWeekCount * cellHeight + (visibleWeekCount - 1) * cellSpacing + 2 * borderMargin
	}

	private var verticalInset: CGFloat {
		(viewportHeight - cellHeight) / 2
	}

	private var earliestMonth: Date {
		timeline.months.first?.monthStart ?? UsageCalendar.monthStart(for: now, calendar: calendar)
	}

	private var latestMonth: Date {
		timeline.months.last?.monthStart ?? UsageCalendar.monthStart(for: now, calendar: calendar)
	}

	private var todayStart: Date {
		calendar.startOfDay(for: now)
	}

	private func clampedMonth(_ date: Date) -> Date {
		let month = UsageCalendar.monthStart(for: date, calendar: calendar)
		return min(max(month, earliestMonth), latestMonth)
	}

	private var activeMonth: Date {
		if case .month = selection { return clampedMonth(monthStart) }
		return clampedMonth(visibleMonthStart ?? monthStart)
	}

	private var isMonthFilter: Bool {
		if case .month = selection { return true }
		return false
	}

	private var isTodaySelected: Bool {
		guard case .day(let date) = selection else { return false }
		return calendar.isDate(date, inSameDayAs: now)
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

	private func rowAnchorID(_ weekStart: Date) -> String {
		"week-\(weekStart.timeIntervalSinceReferenceDate)"
	}

	private func monthCenterAnchorID(_ monthStart: Date) -> String {
		"month-center-\(monthStart.timeIntervalSinceReferenceDate)"
	}

	private func gapAnchors() -> [Int: [String]] {
		var anchors: [Int: [String]] = [:]
		let indexByWeek = Dictionary(uniqueKeysWithValues: timeline.weeks.enumerated().map { ($0.element.weekStart, $0.offset) })
		for block in timeline.monthBlocks(calendar: calendar) {
			let indices = block.weekStarts.compactMap { indexByWeek[$0] }.sorted()
			guard indices.count >= 2, indices.count.isMultiple(of: 2) else { continue }
			let upperIndex = indices[indices.count / 2 - 1]
			anchors[upperIndex, default: []].append(monthCenterAnchorID(block.monthStart))
		}
		return anchors
	}

	var body: some View {
		ScrollViewReader { proxy in
			IOSCard(padding: 12) {
				VStack(alignment: .leading, spacing: 10) {
					header(proxy: proxy)
					htmlColumns
					grid(proxy: proxy)
				}
				.padding(.horizontal, 4)
			}
			.onAppear {
				positionInitially(proxy: proxy)
			}
			.onChange(of: timeline.weeks.first?.weekStart) { _, _ in
				recenterAfterTimelineChange(proxy: proxy)
			}
			.onChange(of: timeline.weeks.last?.weekStart) { _, _ in
				recenterAfterTimelineChange(proxy: proxy)
			}
		}
	}

	private var htmlColumns: some View {
		HStack(spacing: cellSpacing) {
			Text("Month")
				.font(.system(size: 6.5, weight: .semibold))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.minimumScaleFactor(0.7)
				.frame(width: monthColumnWidth, height: 16)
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
	}

	private func header(proxy: ScrollViewProxy) -> some View {
		HStack(alignment: .center, spacing: 6) {
			VStack(alignment: .leading, spacing: 2) {
				Text(UsageCalendar.monthLabel(startingAt: activeMonth, calendar: calendar))
					.font(.headline)
				selectionSubtitle
			}
			Spacer(minLength: 4)
			Button {
				scrollAdjacentMonth(delta: -1, proxy: proxy)
			} label: {
				Image(systemName: "chevron.left")
					.font(.footnote.weight(.semibold))
					.frame(width: 30, height: 30)
			}
			.buttonStyle(.bordered)
			.controlSize(.small)
			.disabled(activeMonth <= earliestMonth)
			.accessibilityLabel("Previous month")
			Button {
				scrollAdjacentMonth(delta: 1, proxy: proxy)
			} label: {
				Image(systemName: "chevron.right")
					.font(.footnote.weight(.semibold))
					.frame(width: 30, height: 30)
			}
			.buttonStyle(.bordered)
			.controlSize(.small)
			.disabled(activeMonth >= latestMonth)
			.accessibilityLabel("Next month")
			Button("Today") {
				onToday()
				scrollToMonth(latestMonth, proxy: proxy, animated: true)
			}
			.font(.caption.weight(.semibold))
			.buttonStyle(.bordered)
			.controlSize(.small)
			.disabled(activeMonth == latestMonth && isTodaySelected)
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

	private func grid(proxy: ScrollViewProxy) -> some View {
		let dayMap = Dictionary(uniqueKeysWithValues: timeline.days.map { ($0.date, $0) })
		let blocks = timeline.monthBlocks(calendar: calendar)
		let blockByWeek = Dictionary(uniqueKeysWithValues: blocks.flatMap { block in
			block.weekStarts.map { ($0, block.monthStart) }
		})
		let anchors = gapAnchors()
		let maxDay = max(1, timeline.days.map(\.seconds).max() ?? 1)
		let weekTotals = Dictionary(uniqueKeysWithValues: timeline.weeks.map { week in
			let total = week.days.reduce(0.0) { sum, cell in
				sum + (dayMap[calendar.startOfDay(for: cell.date)]?.seconds ?? 0)
			}
			return (week.weekStart, total)
		})
		let maxWeek = max(1, weekTotals.values.max() ?? 1)
		return ScrollView(.vertical, showsIndicators: false) {
			HStack(alignment: .top, spacing: cellSpacing) {
				VStack(spacing: cellSpacing) {
					ForEach(blocks) { block in
						let rowCount = max(1, block.weekStarts.count)
						let height = CGFloat(rowCount) * cellHeight + CGFloat(rowCount - 1) * cellSpacing
						UsageCalendarMonthLabel(
							monthStart: block.monthStart,
							height: height,
							width: monthColumnWidth,
							fontSize: monthLetterSize,
							isActive: isMonthFilter && calendar.isDate(block.monthStart, inSameDayAs: activeMonth),
							calendar: calendar,
							onSelect: { selectMonth(block.monthStart, proxy: proxy) }
						)
					}
				}
				.frame(width: monthColumnWidth)
				VStack(spacing: 0) {
					ForEach(Array(timeline.weeks.enumerated()), id: \.element.weekStart) { index, week in
						let topPadding: CGFloat = index == 0 ? 0 : (anchors[index - 1] == nil ? cellSpacing : (cellSpacing - 1) / 2)
						let rowBlock = blockByWeek[week.weekStart] ?? activeMonth
						weekRow(
							week,
							rowIndex: index,
							dayMap: dayMap,
							weekTotal: weekTotals[week.weekStart] ?? 0,
							maxDay: maxDay,
							maxWeek: maxWeek,
							isRowActive: calendar.isDate(rowBlock, inSameDayAs: activeMonth),
							proxy: proxy
						)
						.frame(height: cellHeight)
						.id(rowAnchorID(week.weekStart))
						.padding(.top, topPadding)
						if let rowAnchors = anchors[index] {
							ZStack {
								ForEach(Array(rowAnchors.enumerated()), id: \.offset) { _, anchor in
									Color.clear
										.frame(height: 1)
										.id(anchor)
								}
							}
							.frame(height: 1)
							.padding(.top, (cellSpacing - 1) / 2)
						}
					}
				}
				.frame(maxWidth: .infinity)
			}
			.padding(.vertical, verticalInset)
		}
		.frame(height: viewportHeight)
		.clipped()
		.onScrollGeometryChange(for: ScrollMetrics.self) { geometry in
			ScrollMetrics(
				offset: geometry.contentOffset.y + geometry.contentInsets.top,
				visibleHeight: max(0, geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom)
			)
		} action: { _, metrics in
			handleScroll(metrics)
		}
	}

	private func weekRow(
		_ week: UsageCalendarWeekRow,
		rowIndex: Int,
		dayMap: [Date: UsageDayBucket],
		weekTotal: Double,
		maxDay: Double,
		maxWeek: Double,
		isRowActive: Bool,
		proxy: ScrollViewProxy
	) -> some View {
		HStack(spacing: cellSpacing) {
			weekButton(week, total: weekTotal, maxWeek: maxWeek, isInActiveMonth: isRowActive, proxy: proxy)
			ForEach(Array(week.days.enumerated()), id: \.element.date) { _, cell in
				dayButton(cell, dayMap: dayMap, maxDay: maxDay, isRowActive: isRowActive, proxy: proxy)
			}
		}
	}

	private func weekButton(_ week: UsageCalendarWeekRow, total: Double, maxWeek: Double, isInActiveMonth: Bool, proxy: ScrollViewProxy) -> some View {
		let isSelected = selection.selectedWeekStart.map { calendar.isDate($0, inSameDayAs: week.weekStart) } ?? false
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: week.weekStart, calendar: calendar)
		let disabled = week.weekStart > UsageWeekCalendar.weekStart(for: now, calendar: calendar) || weekEnd <= earliestDay
		let ratio = maxWeek > 0 ? min(1, max(0, total / maxWeek)) : 0
		let fill = total > 0 ? ScreenTimePalette.heat(ratio: ratio, selected: isSelected) : Color.secondary.opacity(0.08)
		return Button {
			let targetMonth = weekTouchesActiveMonth(week) ? activeMonth : UsageCalendar.ownerMonthStart(for: week, calendar: calendar)
			if case .week(let selected) = selection, calendar.isDate(selected, inSameDayAs: week.weekStart) {
				scrollToMonth(targetMonth, proxy: proxy, animated: true)
			}
			onSelectWeek(week.weekStart, targetMonth)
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
			.opacity(isInActiveMonth ? 1 : 0.4)
		}
		.buttonStyle(.plain)
		.disabled(disabled)
		.accessibilityLabel("Week \(week.weekNumber), \(UsageWeekCalendar.rangeLabel(startingAt: week.weekStart, calendar: calendar)), \(TimeSupport.formatDuration(total))")
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
	}

	private func dayButton(
		_ cell: UsageCalendarCell,
		dayMap: [Date: UsageDayBucket],
		maxDay: Double,
		isRowActive: Bool,
		proxy: ScrollViewProxy
	) -> some View {
		let day = calendar.startOfDay(for: cell.date)
		let isSelected = selection.selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
		let isToday = calendar.isDate(day, inSameDayAs: now)
		let disabled = day > todayStart || day < earliestDay
		let seconds = dayMap[day]?.seconds ?? 0
		let ratio = maxDay > 0 ? min(1, max(0, seconds / maxDay)) : 0
		let fill = heatColor(ratio: ratio, seconds: seconds, selected: isSelected)
		let dayNumber = calendar.component(.day, from: day)
		let durationText = seconds > 0 ? TimeSupport.formatCompactDuration(seconds) : " "
		let label = "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(TimeSupport.formatDuration(seconds))"
		let activeMonthEnd = UsageCalendar.monthEnd(startingAt: activeMonth, calendar: calendar)
		let isInActiveMonth = isRowActive && day >= activeMonth && day < activeMonthEnd
		return Button {
			let dayMonth = UsageCalendar.monthStart(for: day, calendar: calendar)
			if case .day(let selected) = selection, calendar.isDate(selected, inSameDayAs: day) {
				scrollToMonth(dayMonth, proxy: proxy, animated: true)
			} else if !calendar.isDate(dayMonth, inSameDayAs: activeMonth) {
				scrollToMonth(dayMonth, proxy: proxy, animated: true)
			}
			onSelectDay(day)
		} label: {
			VStack(spacing: 1) {
				Text("\(dayNumber)")
					.font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium))
					.monospacedDigit()
					.foregroundStyle(isInActiveMonth ? Color.primary : Color.secondary)
				Text(durationText)
					.font(.system(size: 7.5, weight: .medium))
					.monospacedDigit()
					.foregroundStyle(Color.primary.opacity(isInActiveMonth ? 0.82 : 0.5))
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
			.opacity(isInActiveMonth ? 1 : 0.35)
			.contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
		}
		.buttonStyle(.plain)
		.disabled(disabled)
		.accessibilityLabel(label)
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
	}

	private func weekTouchesActiveMonth(_ week: UsageCalendarWeekRow) -> Bool {
		let monthEnd = UsageCalendar.monthEnd(startingAt: activeMonth, calendar: calendar)
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: week.weekStart, calendar: calendar)
		return week.weekStart < monthEnd && weekEnd > activeMonth
	}

	private func heatColor(ratio: Double, seconds: Double, selected: Bool) -> Color {
		guard seconds > 0 else {
			return Color.secondary.opacity(selected ? 0.18 : 0.08)
		}
		return ScreenTimePalette.heat(ratio: ratio, selected: selected)
	}

	private func selectMonth(_ target: Date, proxy: ScrollViewProxy) {
		let month = clampedMonth(target)
		onSelectMonth(month)
		scrollToMonth(month, proxy: proxy, animated: true)
	}

	private func monthCenterTarget(_ target: Date) -> String? {
		let month = clampedMonth(target)
		guard let block = timeline.monthBlock(forMonthStartingAt: month, calendar: calendar), !block.weekStarts.isEmpty else { return nil }
		if block.weekStarts.count.isMultiple(of: 2) {
			return monthCenterAnchorID(month)
		}
		return rowAnchorID(block.weekStarts[block.weekStarts.count / 2])
	}

	private func scrollAdjacentMonth(delta: Int, proxy: ScrollViewProxy) {
		guard let raw = calendar.date(byAdding: .month, value: delta, to: activeMonth) else { return }
		let target = clampedMonth(raw)
		guard target != activeMonth else { return }
		scrollToMonth(target, proxy: proxy, animated: true)
	}

	private func scrollToMonth(_ target: Date, proxy: ScrollViewProxy, animated: Bool) {
		guard let id = monthCenterTarget(target) else { return }
		if animated {
			withAnimation(.snappy(duration: 0.28)) {
				proxy.scrollTo(id, anchor: .center)
			}
		} else {
			proxy.scrollTo(id, anchor: .center)
		}
	}

	private func positionInitially(proxy: ScrollViewProxy) {
		guard !isPositioned, !timeline.weeks.isEmpty else { return }
		let target = clampedMonth(monthStart)
		visibleMonthStart = target
		DispatchQueue.main.async {
			scrollToMonth(target, proxy: proxy, animated: false)
			Task { @MainActor in
				try? await Task.sleep(for: .milliseconds(60))
				isPositioned = true
			}
		}
	}

	private func recenterAfterTimelineChange(proxy: ScrollViewProxy) {
		guard isPositioned, !timeline.weeks.isEmpty else { return }
		let target = clampedMonth(activeMonth)
		visibleMonthStart = target
		DispatchQueue.main.async {
			scrollToMonth(target, proxy: proxy, animated: false)
		}
	}

	private func handleScroll(_ metrics: ScrollMetrics) {
		guard isPositioned, !timeline.weeks.isEmpty else { return }
		let minY = metrics.offset
		let maxY = metrics.offset + metrics.visibleHeight
		var weights: [Date: Double] = [:]
		for (index, week) in timeline.weeks.enumerated() {
			let top = verticalInset + CGFloat(index) * (cellHeight + cellSpacing)
			let bottom = top + cellHeight
			let overlap = max(0, min(maxY, bottom) - max(minY, top))
			if overlap > 0 {
				weights[week.weekStart] = min(1, overlap / cellHeight)
			}
		}
		guard let majority = UsageCalendar.majorityVisibleMonth(
			visibleWeekWeights: weights,
			weeks: timeline.weeks,
			current: activeMonth,
			calendar: calendar
		) else { return }
		let target = clampedMonth(majority)
		if visibleMonthStart == nil || !calendar.isDate(visibleMonthStart!, inSameDayAs: target) {
			visibleMonthStart = target
			onVisibleMonthChange(target)
		}
	}
}
