import SwiftUI
import LibreScreenTimeCore

struct IOSUsageCalendarView: View {
	let timeline: UsageCalendarTimeline
	let selection: UsageCalendarSelection
	let monthStart: Date
	let earliestDay: Date
	let now: Date
	let selectedDeviceIDs: Set<String>?
	let selectedTotalSeconds: Double
	let selectedTotalIsEstimate: Bool
	let onSelectWeekday: (Int) -> Void
	let onSelectWeeks: () -> Void
	let onSelectMonths: () -> Void
	let onSelectDay: (Date) -> Void
	let onSelectWeek: (Date, Date) -> Void
	let onSelectMonth: (Date) -> Void
	let onVisibleMonthChange: (Date) -> Void
	let onToday: () -> Void

	@State private var visibleMonthStart: Date?
	@State private var isPositioned = false
	@State private var dayCellWidth: CGFloat = 0
	@State private var fullDayTextWidth: CGFloat = 0

	private let calendar = Calendar.current
	private let cellHeight: CGFloat = 40
	private let cellSpacing: CGFloat = 4
	private let monthColumnWidth: CGFloat = 24
	private let monthLetterSize: CGFloat = 8.5
	private let weekColumnWidth: CGFloat = 42
	private let visibleWeekCount: CGFloat = 5
	private let gridPadding: CGFloat = 4
	private let horizontalPadding: CGFloat = 3

	private struct ScrollMetrics: Equatable {
		var offset: CGFloat
		var visibleHeight: CGFloat
	}

	private var viewportHeight: CGFloat {
		visibleWeekCount * cellHeight + (visibleWeekCount - 1) * cellSpacing + 2 * gridPadding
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

	private func weekdayNumber(forColumn column: Int) -> Int {
		((calendar.firstWeekday - 1 + column) % 7) + 1
	}

	private func hasSelectableWeekday(_ weekday: Int) -> Bool {
		!UsageCalendar.weekdayDates(forWeekday: weekday, from: earliestDay, through: now, calendar: calendar).isEmpty
	}

	private func weekdayHeaderTooltip(for weekday: Int) -> String? {
		let plural = UsageCalendar.weekdayPluralName(forWeekday: weekday, calendar: calendar)
		switch selection {
		case .weekday(let selected) where selected == weekday:
			return nil
		default:
			return "Select all \(plural)"
		}
	}

	private func handleWeekdayHeaderClick(_ weekday: Int, proxy: ScrollViewProxy) {
		if case .weekday(let selected) = selection, selected == weekday {
			if let month = UsageCalendar.majorityMonth(forWeekday: weekday, from: earliestDay, through: now, calendar: calendar) {
				let target = clampedMonth(month)
				onSelectMonth(target)
				scrollToMonth(target, proxy: proxy, animated: true)
			}
			return
		}
		onSelectWeekday(weekday)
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
				VStack(alignment: .leading, spacing: 0) {
					header(proxy: proxy)
					htmlColumns(proxy: proxy)
						.padding(.top, 6)
					grid(proxy: proxy)
				}
				.padding(.horizontal, 4)
			}
			.background(alignment: .topLeading) {
				Text(longestFullDayText)
					.font(.system(size: 7.5, weight: .medium))
					.monospacedDigit()
					.fixedSize()
					.opacity(0)
					.accessibilityHidden(true)
					.onGeometryChange(for: CGFloat.self) { geometry in
						geometry.size.width
					} action: { width in
						if abs(fullDayTextWidth - width) > 0.01 { fullDayTextWidth = width }
					}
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

	private func weekdayHeaderRow(_ symbols: [String], proxy: ScrollViewProxy) -> some View {
		HStack(spacing: cellSpacing) {
			ForEach(Array(symbols.enumerated()), id: \.offset) { column, symbol in
				let weekday = weekdayNumber(forColumn: column)
				let enabled = hasSelectableWeekday(weekday)
				let isSelected = selection.selectedWeekday == weekday
				let tooltip = enabled ? weekdayHeaderTooltip(for: weekday) : nil
				let label = tooltip ?? UsageCalendar.weekdayPluralName(forWeekday: weekday, calendar: calendar)
				Button {
					handleWeekdayHeaderClick(weekday, proxy: proxy)
				} label: {
					Text(symbol)
						.font(.system(size: 8, weight: .semibold))
						.foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
						.lineLimit(1)
						.fixedSize(horizontal: true, vertical: false)
						.frame(maxWidth: .infinity, minHeight: 16)
						.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.focusEffectDisabled()
				.disabled(!enabled)
				.accessibilityLabel(label)
				.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
			}
		}
	}

	private func htmlColumns(proxy: ScrollViewProxy) -> some View {
		HStack(spacing: cellSpacing) {
			Button {
				onSelectMonths()
			} label: {
				Text("Month")
					.font(.system(size: 8, weight: .semibold))
					.foregroundStyle(selection == .months ? Color.accentColor : Color.secondary)
					.lineLimit(1)
					.minimumScaleFactor(0.7)
					.frame(width: monthColumnWidth, height: 16)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.focusEffectDisabled()
			.accessibilityLabel("Select all visible Months")
			.accessibilityAddTraits(selection == .months ? [.isButton, .isSelected] : .isButton)
			Button {
				onSelectWeeks()
			} label: {
				ViewThatFits(in: .horizontal) {
					Text("Week")
					Text("Wk")
				}
				.font(.system(size: 8, weight: .semibold))
				.foregroundStyle(selection == .weeks ? Color.accentColor : Color.secondary)
				.lineLimit(1)
				.frame(width: weekColumnWidth, height: 16)
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.focusEffectDisabled()
			.accessibilityLabel("Select all visible Weeks")
			.accessibilityAddTraits(selection == .weeks ? [.isButton, .isSelected] : .isButton)
			ViewThatFits(in: .horizontal) {
				weekdayHeaderRow(fullWeekdaySymbols, proxy: proxy)
				weekdayHeaderRow(shortWeekdaySymbols, proxy: proxy)
				weekdayHeaderRow(veryShortWeekdaySymbols, proxy: proxy)
			}
		}
		.padding(.horizontal, horizontalPadding)
	}

	private var headerTitle: String {
		switch selection {
		case .month:
			return "\(calendar.component(.year, from: activeMonth)) \(UsageCalendar.monthName(startingAt: activeMonth, calendar: calendar))"
		case .weekday(let weekday):
			return UsageCalendar.weekdayPluralName(forWeekday: weekday, calendar: calendar)
		case .weeks:
			return "Weeks"
		case .months:
			return "Months"
		case .week(let weekStart):
			return "\(calendar.component(.yearForWeekOfYear, from: weekStart)) Week \(UsageCalendar.weekNumber(for: weekStart, calendar: calendar))"
		case .day(let date):
			return "\(calendar.component(.year, from: date)) \(UsageCalendar.monthName(startingAt: date, calendar: calendar)) \(calendar.component(.day, from: date))"
		}
	}

	private var selectedDateRangeLabel: String {
		switch selection {
		case .month:
			return UsageCalendar.monthRangeLabel(startingAt: activeMonth, earliestDay: earliestDay, now: now, calendar: calendar)
		case .week(let weekStart):
			return UsageWeekCalendar.rangeLabel(startingAt: weekStart, calendar: calendar)
		case .day(let date):
			if calendar.isDate(date, inSameDayAs: now) { return "Today" }
			if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
				return "Yesterday"
			}
			return date.formatted(.dateTime.weekday(.wide))
		case .weekday(let weekday):
			return UsageCalendar.weekdayDatesLabel(forWeekday: weekday, from: earliestDay, through: now, calendar: calendar)
		case .weeks:
			return UsageCalendar.weeksLabel(forWeekStarts: timeline.weeks.map(\.weekStart), calendar: calendar)
		case .months:
			return UsageCalendar.monthsLabel(forMonthStarts: timeline.months.map(\.monthStart), calendar: calendar)
		}
	}

	private func headlineLeftGroup(scale: CGFloat) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
			Text(headerTitle)
				.font(.system(size: 17 * scale, weight: .semibold))
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
			Text(selectedDateRangeLabel)
				.font(.system(size: 11 * scale, weight: .semibold))
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
				.padding(.horizontal, 7 * scale)
				.padding(.vertical, 3 * scale)
				.background(Color.secondary.opacity(0.12), in: Capsule())
		}
	}

	private func headlineRightGroup(scale: CGFloat) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
			Text(IOSFormat.duration(selectedTotalSeconds))
				.font(.system(size: 15 * scale, weight: .bold, design: .rounded))
				.monospacedDigit()
				.lineLimit(1)
				.fixedSize(horizontal: true, vertical: false)
			if selectedTotalIsEstimate {
				Text("estimate")
					.font(.system(size: 10 * scale, weight: .bold))
					.padding(.horizontal, 5 * scale)
					.padding(.vertical, 2 * scale)
					.background(Color.orange.opacity(0.2), in: Capsule())
			}
		}
	}

	private func compactHeadlineRow(scale: CGFloat) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
			headlineLeftGroup(scale: scale)
			Spacer(minLength: 6 * scale)
			headlineRightGroup(scale: scale)
		}
		.frame(maxWidth: .infinity)
	}

	private func headlineWithButtonsGroup(scale: CGFloat) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 6 * scale) {
			headlineLeftGroup(scale: scale)
			headlineRightGroup(scale: scale)
		}
	}

	private func headerButtons(proxy: ScrollViewProxy) -> some View {
		HStack(alignment: .center, spacing: 6) {
			Button {
				stepSelection(delta: -1, proxy: proxy)
			} label: {
				Image(systemName: "chevron.left")
					.font(.footnote.weight(.semibold))
					.frame(width: 30, height: 30)
			}
			.buttonStyle(.bordered)
			.controlSize(.small)
			.disabled(!canStep(delta: -1))
			.accessibilityLabel(previousStepLabel)
			Button {
				stepSelection(delta: 1, proxy: proxy)
			} label: {
				Image(systemName: "chevron.right")
					.font(.footnote.weight(.semibold))
					.frame(width: 30, height: 30)
			}
			.buttonStyle(.bordered)
			.controlSize(.small)
			.disabled(!canStep(delta: 1))
			.accessibilityLabel(nextStepLabel)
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

	private func header(proxy: ScrollViewProxy) -> some View {
		ViewThatFits(in: .horizontal) {
			HStack(alignment: .center, spacing: 6) {
				headlineWithButtonsGroup(scale: 1)
				Spacer(minLength: 4)
				headerButtons(proxy: proxy)
			}
			compactHeadlineRow(scale: 1)
			compactHeadlineRow(scale: 0.92)
			compactHeadlineRow(scale: 0.84)
			compactHeadlineRow(scale: 0.76)
			compactHeadlineRow(scale: 0.68)
			compactHeadlineRow(scale: 0.60)
			compactHeadlineRow(scale: 0.52)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.horizontal, horizontalPadding)
	}

	private var gridFrameHeight: CGFloat {
		let rowCount = timeline.weeks.count
		guard rowCount > 0 else { return cellHeight + 2 * gridPadding }
		let contentHeight = CGFloat(rowCount) * cellHeight + CGFloat(rowCount - 1) * cellSpacing + 2 * gridPadding
		return min(viewportHeight, contentHeight)
	}

	private func grid(proxy: ScrollViewProxy) -> some View {
		let dayMap = Dictionary(uniqueKeysWithValues: timeline.days.map { ($0.date, $0) })
		let blocks = timeline.monthBlocks(calendar: calendar)
		let blockByWeek = Dictionary(uniqueKeysWithValues: blocks.flatMap { block in
			block.weekStarts.map { ($0, block.monthStart) }
		})
		let anchors = gapAnchors()
		let maxDay = max(1, timeline.days.map { $0.seconds(for: selectedDeviceIDs) }.max() ?? 1)
		let weekTotals = Dictionary(uniqueKeysWithValues: timeline.weeks.map { week in
			let total = week.days.reduce(0.0) { sum, cell in
				sum + (dayMap[calendar.startOfDay(for: cell.date)]?.seconds(for: selectedDeviceIDs) ?? 0)
			}
			return (week.weekStart, total)
		})
		let maxWeek = max(1, weekTotals.values.max() ?? 1)
		let compactDayTotals = usesCompactDayTotals
		return ScrollView(.vertical, showsIndicators: false) {
			HStack(alignment: .top, spacing: cellSpacing) {
				VStack(spacing: cellSpacing) {
					ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
						let rowCount = max(1, block.weekStarts.count)
						let height = CGFloat(rowCount) * cellHeight + CGFloat(rowCount - 1) * cellSpacing
						UsageCalendarMonthLabel(
							monthStart: block.monthStart,
							height: height,
							topExpansion: index == 0 ? cellSpacing : 0,
							bottomExpansion: cellSpacing,
							width: monthColumnWidth,
							fontSize: monthLetterSize,
							isActive: (isMonthFilter && calendar.isDate(block.monthStart, inSameDayAs: activeMonth)) || selection == .months,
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
							ownerMonth: clampedMonth(rowBlock),
							compactDayTotals: compactDayTotals,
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
			.padding(.vertical, gridPadding)
			.padding(.horizontal, horizontalPadding)
			.background {
				UsageCalendarMonthDivider(
					timeline: timeline,
					cellHeight: cellHeight,
					cellSpacing: cellSpacing,
					weekColumnWidth: weekColumnWidth,
					monthColumnWidth: monthColumnWidth,
					verticalPadding: gridPadding,
					horizontalPadding: horizontalPadding,
					calendar: calendar
				)
			}
		}
		.frame(height: gridFrameHeight)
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
		ownerMonth: Date,
		compactDayTotals: Bool,
		proxy: ScrollViewProxy
	) -> some View {
		HStack(spacing: cellSpacing) {
			weekButton(week, total: weekTotal, maxWeek: maxWeek, ownerMonth: ownerMonth, proxy: proxy)
			ForEach(Array(week.days.enumerated()), id: \.element.date) { _, cell in
				dayButton(cell, dayMap: dayMap, maxDay: maxDay, compactDayTotals: compactDayTotals, proxy: proxy)
			}
		}
	}

	private func weekButton(_ week: UsageCalendarWeekRow, total: Double, maxWeek: Double, ownerMonth: Date, proxy: ScrollViewProxy) -> some View {
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: week.weekStart, calendar: calendar)
		let disabled = week.weekStart > UsageWeekCalendar.weekStart(for: now, calendar: calendar) || weekEnd <= earliestDay
		let selectedByWeek = selection.selectedWeekStart.map { calendar.isDate($0, inSameDayAs: week.weekStart) } ?? false
		let isSelected = selectedByWeek || (selection == .weeks && !disabled)
		let ratio = maxWeek > 0 ? min(1, max(0, total / maxWeek)) : 0
		let fill = total > 0 ? ScreenTimePalette.heat(ratio: ratio, selected: isSelected) : Color.secondary.opacity(0.08)
		return Button {
			let targetMonth = ownerMonth
			visibleMonthStart = targetMonth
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
				Text(total > 0 ? UsageCalendarFormatting.compactCellDuration(total) : " ")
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

	private func dayButton(
		_ cell: UsageCalendarCell,
		dayMap: [Date: UsageDayBucket],
		maxDay: Double,
		compactDayTotals: Bool,
		proxy: ScrollViewProxy
	) -> some View {
		let day = calendar.startOfDay(for: cell.date)
		let disabled = day > todayStart || day < earliestDay
		let isSelectedByDay = selection.selectedDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
		let isSelectedByWeekday = selection.selectedWeekday.map { $0 == calendar.component(.weekday, from: day) } ?? false
		let isSelectedByWeek = selection.selectedWeekStart.map { calendar.isDate(UsageWeekCalendar.weekStart(for: day, calendar: calendar), inSameDayAs: $0) } ?? false
		let isSelectedByWeeks = selection == .weeks
		let isSelected = isSelectedByDay || ((isSelectedByWeekday || isSelectedByWeek || isSelectedByWeeks) && !disabled)
		let isToday = calendar.isDate(day, inSameDayAs: now)
		let seconds = dayMap[day]?.seconds(for: selectedDeviceIDs) ?? 0
		let ratio = maxDay > 0 ? min(1, max(0, seconds / maxDay)) : 0
		let fill = heatColor(ratio: ratio, seconds: seconds, selected: isSelected)
		let dayNumber = calendar.component(.day, from: day)
		let durationText = seconds > 0 ? (compactDayTotals ? UsageCalendarFormatting.compactCellDuration(seconds) : UsageCalendarFormatting.fullDayDuration(seconds)) : " "
		let label = "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(TimeSupport.formatDuration(seconds))"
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
					.foregroundStyle(Color.primary)
				Text(durationText)
					.font(.system(size: 7.5, weight: .medium))
					.monospacedDigit()
					.foregroundStyle(Color.primary.opacity(0.82))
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
			.contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
		}
		.buttonStyle(.plain)
		.disabled(disabled)
		.onGeometryChange(for: CGFloat.self) { geometry in
			geometry.size.width
		} action: { width in
			if abs(dayCellWidth - width) > 0.01 { dayCellWidth = width }
		}
		.accessibilityLabel(label)
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
	}

	private var availableDaySeconds: [Double] {
		let earliest = calendar.startOfDay(for: earliestDay)
		return timeline.days.compactMap { bucket in
			let day = calendar.startOfDay(for: bucket.date)
			guard day >= earliest, day <= todayStart else { return nil }
			return bucket.seconds(for: selectedDeviceIDs)
		}
	}

	private var longestFullDayText: String {
		availableDaySeconds
			.filter { $0 > 0 }
			.map { UsageCalendarFormatting.fullDayDuration($0) }
			.max { lhs, rhs in lhs.count < rhs.count } ?? "0s"
	}

	private var usesCompactDayTotals: Bool {
		if UsageCalendarFormatting.hasNonDualUnitDay(availableDaySeconds) { return true }
		guard dayCellWidth > 0, fullDayTextWidth > 0 else { return false }
		return fullDayTextWidth > dayCellWidth - 2
	}

	private func heatColor(ratio: Double, seconds: Double, selected: Bool) -> Color {
		guard seconds > 0 else {
			return Color.secondary.opacity(selected ? 0.18 : 0.08)
		}
		return ScreenTimePalette.heat(ratio: ratio, selected: selected)
	}

	private func selectMonth(_ target: Date, proxy: ScrollViewProxy) {
		let month = clampedMonth(target)
		if isMonthFilter && calendar.isDate(month, inSameDayAs: activeMonth) {
			onToday()
			scrollToMonth(latestMonth, proxy: proxy, animated: true)
			return
		}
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

	private var selectableWeekdays: [Int] {
		(0..<7).map(weekdayNumber(forColumn:)).filter(hasSelectableWeekday)
	}

	private var anchorWeekStart: Date? {
		if let last = timeline.monthBlock(forMonthStartingAt: activeMonth, calendar: calendar)?.weekStarts.last {
			return last
		}
		return timeline.weeks.last?.weekStart
	}

	private func weekStepTarget(delta: Int, from weekStart: Date) -> (row: UsageCalendarWeekRow, month: Date)? {
		guard let raw = calendar.date(byAdding: .day, value: delta * 7, to: weekStart) else { return nil }
		let target = UsageWeekCalendar.weekStart(for: raw, calendar: calendar)
		let targetEnd = UsageWeekCalendar.weekEnd(startingAt: target, calendar: calendar)
		guard target <= UsageWeekCalendar.weekStart(for: now, calendar: calendar),
			targetEnd > earliestDay,
			let row = timeline.weeks.first(where: { calendar.isDate($0.weekStart, inSameDayAs: target) }) else { return nil }
		return (row, clampedMonth(UsageCalendar.ownerMonthStart(for: row, calendar: calendar)))
	}

	private func monthStepTarget(delta: Int, from month: Date) -> Date? {
		guard let raw = calendar.date(byAdding: .month, value: delta, to: month) else { return nil }
		let target = clampedMonth(raw)
		return target == month ? nil : target
	}

	private var previousStepLabel: String {
		switch selection {
		case .day: return "Previous day"
		case .week, .weeks: return "Previous week"
		case .month, .months: return "Previous month"
		case .weekday: return "Previous weekday"
		}
	}

	private var nextStepLabel: String {
		switch selection {
		case .day: return "Next day"
		case .week, .weeks: return "Next week"
		case .month, .months: return "Next month"
		case .weekday: return "Next weekday"
		}
	}

	private func canStep(delta: Int) -> Bool {
		switch selection {
		case .day(let date):
			guard let raw = calendar.date(byAdding: .day, value: delta, to: calendar.startOfDay(for: date)) else { return false }
			let target = calendar.startOfDay(for: raw)
			guard target >= calendar.startOfDay(for: earliestDay), target <= todayStart else { return false }
			return timeline.month(containing: target, calendar: calendar) != nil
		case .week(let weekStart):
			return weekStepTarget(delta: delta, from: weekStart) != nil
		case .month:
			return monthStepTarget(delta: delta, from: activeMonth) != nil
		case .weekday(let weekday):
			guard let index = selectableWeekdays.firstIndex(of: weekday) else { return false }
			return selectableWeekdays.indices.contains(index + delta)
		case .weeks:
			guard let anchor = anchorWeekStart else { return false }
			return weekStepTarget(delta: delta, from: anchor) != nil
		case .months:
			return monthStepTarget(delta: delta, from: activeMonth) != nil
		}
	}

	private func stepSelection(delta: Int, proxy: ScrollViewProxy) {
		switch selection {
		case .day(let date):
			guard let raw = calendar.date(byAdding: .day, value: delta, to: calendar.startOfDay(for: date)) else { return }
			let target = calendar.startOfDay(for: raw)
			guard target >= calendar.startOfDay(for: earliestDay), target <= todayStart, timeline.month(containing: target, calendar: calendar) != nil else { return }
			let targetMonth = clampedMonth(target)
			onSelectDay(target)
			scrollToMonth(targetMonth, proxy: proxy, animated: true)
		case .week(let weekStart):
			guard let step = weekStepTarget(delta: delta, from: weekStart) else { return }
			visibleMonthStart = step.month
			onSelectWeek(step.row.weekStart, step.month)
			withAnimation(.snappy(duration: 0.28)) {
				proxy.scrollTo(rowAnchorID(step.row.weekStart), anchor: .center)
			}
		case .month:
			guard let target = monthStepTarget(delta: delta, from: activeMonth) else { return }
			onSelectMonth(target)
			scrollToMonth(target, proxy: proxy, animated: true)
		case .weekday(let weekday):
			guard let index = selectableWeekdays.firstIndex(of: weekday), selectableWeekdays.indices.contains(index + delta) else { return }
			onSelectWeekday(selectableWeekdays[index + delta])
		case .weeks:
			guard let anchor = anchorWeekStart, let step = weekStepTarget(delta: delta, from: anchor) else { return }
			visibleMonthStart = step.month
			onSelectWeek(step.row.weekStart, step.month)
			withAnimation(.snappy(duration: 0.28)) {
				proxy.scrollTo(rowAnchorID(step.row.weekStart), anchor: .center)
			}
		case .months:
			guard let target = monthStepTarget(delta: delta, from: activeMonth) else { return }
			onSelectMonth(target)
			scrollToMonth(target, proxy: proxy, animated: true)
		}
	}

	private func scrollToMonth(_ target: Date, proxy: ScrollViewProxy, animated: Bool) {
		let target = clampedMonth(target)
		visibleMonthStart = target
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
			let top = gridPadding + CGFloat(index) * (cellHeight + cellSpacing)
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


private extension View {
	@ViewBuilder
	func calendarHelp(_ text: String?) -> some View {
		self
	}
}
