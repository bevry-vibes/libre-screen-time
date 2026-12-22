import Foundation
import SwiftUI
import LibreScreenTimeCore

private struct SyncedReloadOutput: Sendable {
	var combined: SyncedMacStore.Combined?
	var monthStart: Date
	var earliestDay: Date
	var earliestMonthStart: Date
	var latestMonthStart: Date
	var selection: UsageCalendarSelection
	var monthReport: UsageMonthReport
	var selectedReport: UsageReport
	var weekReport: UsageWeekReport?
}

private func syncedValidatedSelection(_ candidate: UsageCalendarSelection, monthStart: Date, earliestDay: Date, now: Date, calendar: Calendar) -> UsageCalendarSelection {
	let todayStart = calendar.startOfDay(for: now)
	let monthEnd = UsageCalendar.monthEnd(startingAt: monthStart, calendar: calendar)
	let fallback: UsageCalendarSelection = monthStart == UsageCalendar.monthStart(for: now, calendar: calendar) ? .day(todayStart) : .month
	switch candidate {
	case .month:
		return .month
	case .day(let date):
		let day = calendar.startOfDay(for: date)
		guard UsageCalendar.monthStart(for: day, calendar: calendar) == monthStart, day >= earliestDay, day <= todayStart else { return fallback }
		return .day(day)
	case .week(let ws):
		let weekStart = UsageWeekCalendar.weekStart(for: ws, calendar: calendar)
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: weekStart, calendar: calendar)
		guard weekStart < monthEnd, weekEnd > monthStart, weekStart <= UsageWeekCalendar.weekStart(for: now, calendar: calendar), weekEnd > earliestDay else { return fallback }
		return .week(weekStart)
	}
}

private func syncedSelectedReport(selection: UsageCalendarSelection, month: UsageMonthReport, combined: SyncedMacStore.Combined?, now: Date, calendar: Calendar) -> (report: UsageReport, week: UsageWeekReport?) {
	let samples = combined?.samples ?? []
	let devices = combined?.devices ?? []
	let notes = combined?.notes ?? []
	let generatedAt = combined?.generatedAt ?? now
	switch selection {
	case .month:
		return (month.report, nil)
	case .day(let date):
		let dayStart = calendar.startOfDay(for: date)
		let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
		let end = min(nextDay, now)
		if end > dayStart {
			let query = UsageQuery(start: dayStart, end: end)
			return (UsageAnalytics.report(samples: samples, devices: devices, query: query, notes: notes, generatedAt: generatedAt), nil)
		}
		let emptyQuery = UsageQuery(start: dayStart, end: dayStart)
		return (UsageAnalytics.report(samples: [], devices: [], query: emptyQuery, notes: notes, generatedAt: generatedAt), nil)
	case .week(let weekStart):
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: weekStart, calendar: calendar)
		let end = min(weekEnd, now)
		if end > weekStart {
			let query = UsageQuery(start: weekStart, end: end)
			let week = UsageAnalytics.weekReport(samples: samples, devices: devices, query: query, weekStart: weekStart, notes: notes, generatedAt: generatedAt, calendar: calendar)
			return (week.report, week)
		}
		let emptyQuery = UsageQuery(start: weekStart, end: weekStart)
		let week = UsageAnalytics.weekReport(samples: [], devices: [], query: emptyQuery, weekStart: weekStart, notes: notes, generatedAt: generatedAt, calendar: calendar)
		return (week.report, week)
	}
}

@MainActor
final class SyncedUsageModel: ObservableObject {
	@Published private(set) var monthReport: UsageMonthReport?
	@Published private(set) var selectedReport: UsageReport?
	@Published private(set) var weekReport: UsageWeekReport?
	@Published private(set) var monthStart: Date = UsageCalendar.monthStart(for: Date())
	@Published private(set) var selection: UsageCalendarSelection = .day(Calendar.current.startOfDay(for: Date()))
	@Published private(set) var earliestDay: Date = Calendar.current.startOfDay(for: Date())
	@Published private(set) var earliestMonthStart: Date = UsageCalendar.monthStart(for: Date())
	@Published private(set) var latestMonthStart: Date = UsageCalendar.monthStart(for: Date())
	@Published private(set) var isLoading = false
	@Published private(set) var errorMessage: String?

	private var combined: SyncedMacStore.Combined?
	private var policy: RetentionPolicy = .unlimited
	private var hiddenDeviceIDs: Set<String> = []
	private var reloadTask: Task<Void, Never>?
	private var selectionTask: Task<Void, Never>?
	private var reloadGeneration = 0
	private var selectionGeneration = 0

	func reload(policy: RetentionPolicy, hiddenDeviceIDs: Set<String> = []) {
		self.policy = policy
		self.hiddenDeviceIDs = hiddenDeviceIDs
		reloadGeneration += 1
		selectionGeneration += 1
		let generation = reloadGeneration
		reloadTask?.cancel()
		selectionTask?.cancel()
		let store = SyncedMacStore.shared
		let preferredMonth = monthStart
		let preferredSelection = selection
		let now = Date()
		isLoading = true
		reloadTask = Task { [weak self] in
			let output = await Task.detached(priority: .userInitiated) { () -> SyncedReloadOutput in
				let calendar = Calendar.current
				let combined = store.combinedSnapshot(policy: policy, now: now, hiddenDeviceIDs: hiddenDeviceIDs)
				let todayStart = calendar.startOfDay(for: now)
				let latestMonth = UsageCalendar.monthStart(for: now, calendar: calendar)
				let cutoff = policy.cutoff(now: now, calendar: calendar)
				let earliestSample = combined?.samples.map(\.start).min()
				let rawEarliest: Date
				if let cutoff {
					if let earliestSample {
						rawEarliest = max(calendar.startOfDay(for: earliestSample), cutoff)
					} else {
						rawEarliest = cutoff
					}
				} else {
					rawEarliest = earliestSample ?? now
				}
				let earliestDay = min(calendar.startOfDay(for: rawEarliest), todayStart)
				let earliestMonth = UsageCalendar.monthStart(for: earliestDay, calendar: calendar)
				let clampedMonth = min(max(UsageCalendar.monthStart(for: preferredMonth, calendar: calendar), earliestMonth), latestMonth)
				let validated = syncedValidatedSelection(preferredSelection, monthStart: clampedMonth, earliestDay: earliestDay, now: now, calendar: calendar)
				let monthEnd = UsageCalendar.monthEnd(startingAt: clampedMonth, calendar: calendar)
				let queryEnd = max(clampedMonth, min(monthEnd, now))
				let monthQuery = UsageQuery(start: clampedMonth, end: queryEnd)
				let samples = combined?.samples ?? []
				let devices = combined?.devices ?? []
				let notes = combined?.notes ?? []
				let generatedAt = combined?.generatedAt ?? now
				let month = UsageAnalytics.monthReport(samples: samples, devices: devices, query: monthQuery, monthStart: clampedMonth, notes: notes, generatedAt: generatedAt, calendar: calendar)
				let selected = syncedSelectedReport(selection: validated, month: month, combined: combined, now: now, calendar: calendar)
				return SyncedReloadOutput(
					combined: combined,
					monthStart: clampedMonth,
					earliestDay: earliestDay,
					earliestMonthStart: earliestMonth,
					latestMonthStart: latestMonth,
					selection: validated,
					monthReport: month,
					selectedReport: selected.report,
					weekReport: selected.week
				)
			}.value
			guard !Task.isCancelled, let self, generation == self.reloadGeneration else { return }
			self.combined = output.combined
			self.monthStart = output.monthStart
			self.earliestDay = output.earliestDay
			self.earliestMonthStart = output.earliestMonthStart
			self.latestMonthStart = output.latestMonthStart
			self.monthReport = output.monthReport
			let currentSelection = self.selection
			let validated = syncedValidatedSelection(currentSelection, monthStart: output.monthStart, earliestDay: output.earliestDay, now: Date(), calendar: .current)
			if currentSelection == output.selection, validated == output.selection {
				self.selectedReport = output.selectedReport
				self.weekReport = output.weekReport
			} else {
				self.selection = validated
				if case .month = validated {
					self.selectedReport = output.monthReport.report
					self.weekReport = nil
				} else {
					self.updateSelectionReport()
				}
			}
			self.isLoading = false
			self.errorMessage = nil
		}
	}

	private func loadMonth(_ targetMonth: Date, selection newSelection: UsageCalendarSelection) {
		guard let combined else {
			reload(policy: policy, hiddenDeviceIDs: hiddenDeviceIDs)
			return
		}
		reloadGeneration += 1
		selectionGeneration += 1
		let generation = reloadGeneration
		reloadTask?.cancel()
		selectionTask?.cancel()
		monthStart = targetMonth
		selection = newSelection
		monthReport = nil
		selectedReport = nil
		weekReport = nil
		isLoading = true
		let now = Date()
		reloadTask = Task { [weak self] in
			let output = await Task.detached(priority: .userInitiated) { () -> (UsageMonthReport, UsageReport, UsageWeekReport?) in
				let calendar = Calendar.current
				let monthEnd = UsageCalendar.monthEnd(startingAt: targetMonth, calendar: calendar)
				let queryEnd = max(targetMonth, min(monthEnd, now))
				let query = UsageQuery(start: targetMonth, end: queryEnd)
				let month = UsageAnalytics.monthReport(samples: combined.samples, devices: combined.devices, query: query, monthStart: targetMonth, notes: combined.notes, generatedAt: combined.generatedAt, calendar: calendar)
				let selected = syncedSelectedReport(selection: newSelection, month: month, combined: combined, now: now, calendar: calendar)
				return (month, selected.report, selected.week)
			}.value
			guard !Task.isCancelled, let self, generation == self.reloadGeneration else { return }
			self.monthReport = output.0
			self.selectedReport = output.1
			self.weekReport = output.2
			self.isLoading = false
			self.errorMessage = nil
		}
	}

	private func updateSelectionReport() {
		selectionGeneration += 1
		let generation = selectionGeneration
		selectionTask?.cancel()
		if case .month = selection {
			selectedReport = monthReport?.report
			weekReport = nil
			return
		}
		guard let month = monthReport, let combined else { return }
		let currentSelection = selection
		let now = Date()
		selectionTask = Task { [weak self] in
			let output = await Task.detached(priority: .userInitiated) {
				let calendar = Calendar.current
				return syncedSelectedReport(selection: currentSelection, month: month, combined: combined, now: now, calendar: calendar)
			}.value
			guard !Task.isCancelled, let self, generation == self.selectionGeneration else { return }
			self.selectedReport = output.report
			self.weekReport = output.week
			self.errorMessage = nil
		}
	}

	func selectDay(_ date: Date) {
		let calendar = Calendar.current
		let now = Date()
		let day = calendar.startOfDay(for: date)
		let todayStart = calendar.startOfDay(for: now)
		guard day <= todayStart, day >= earliestDay else { return }
		let targetMonth = UsageCalendar.monthStart(for: day, calendar: calendar)
		if targetMonth != monthStart {
			let clamped = min(max(targetMonth, earliestMonthStart), latestMonthStart)
			loadMonth(clamped, selection: .day(day))
			return
		}
		if case .day(let selected) = selection, calendar.isDate(selected, inSameDayAs: day) {
			selection = .month
			updateSelectionReport()
			return
		}
		guard monthReport != nil else { return }
		selection = .day(day)
		updateSelectionReport()
	}

	func selectWeek(_ weekStart: Date) {
		let calendar = Calendar.current
		let now = Date()
		let weekStart = UsageWeekCalendar.weekStart(for: weekStart, calendar: calendar)
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: weekStart, calendar: calendar)
		let monthEnd = UsageCalendar.monthEnd(startingAt: monthStart, calendar: calendar)
		guard weekStart < monthEnd, weekEnd > monthStart, weekStart <= UsageWeekCalendar.weekStart(for: now, calendar: calendar), weekEnd > earliestDay else { return }
		if case .week(let selected) = selection, calendar.isDate(selected, inSameDayAs: weekStart) {
			selection = .month
			updateSelectionReport()
			return
		}
		guard monthReport != nil else { return }
		selection = .week(weekStart)
		updateSelectionReport()
	}

	func changeMonth(_ delta: Int) {
		let calendar = Calendar.current
		guard let raw = calendar.date(byAdding: .month, value: delta, to: monthStart) else { return }
		let target = min(max(UsageCalendar.monthStart(for: raw, calendar: calendar), earliestMonthStart), latestMonthStart)
		guard target != monthStart else { return }
		loadMonth(target, selection: .month)
	}

	func goToToday() {
		let calendar = Calendar.current
		let now = Date()
		let today = calendar.startOfDay(for: now)
		let latest = UsageCalendar.monthStart(for: now, calendar: calendar)
		if monthStart == latest, monthReport != nil {
			selection = .day(today)
			updateSelectionReport()
		} else {
			loadMonth(latest, selection: .day(today))
		}
	}
}
