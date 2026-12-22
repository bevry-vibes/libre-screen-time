import Foundation
import SwiftUI
import LibreScreenTimeCore

private struct SyncedReloadOutput: Sendable {
	var combined: SyncedMacStore.Combined?
	var timeline: UsageCalendarTimeline
	var monthStart: Date
	var earliestDay: Date
	var earliestMonthStart: Date
	var latestMonthStart: Date
	var selection: UsageCalendarSelection
	var monthReport: UsageMonthReport
	var selectedReport: UsageReport
	var weekReport: UsageWeekReport?
	var deviceColors: [String: String]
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
	case .weekday(let weekday):
		guard !UsageCalendar.weekdayDates(forWeekday: weekday, from: earliestDay, through: todayStart, calendar: calendar).isEmpty else { return fallback }
		return .weekday(weekday)
	case .weeks, .months:
		return candidate
	}
}

private func syncedMonthReport(monthStart: Date, combined: SyncedMacStore.Combined?, now: Date, calendar: Calendar) -> UsageMonthReport {
	let monthEnd = UsageCalendar.monthEnd(startingAt: monthStart, calendar: calendar)
	let queryEnd = max(monthStart, min(monthEnd, now))
	let query = UsageQuery(start: monthStart, end: queryEnd)
	return UsageAnalytics.monthReport(
		samples: combined?.samples ?? [],
		devices: combined?.devices ?? [],
		query: query,
		monthStart: monthStart,
		notes: combined?.notes ?? [],
		generatedAt: combined?.generatedAt ?? now,
		calendar: calendar
	)
}

private func syncedSelectedReport(selection: UsageCalendarSelection, month: UsageMonthReport? = nil, combined: SyncedMacStore.Combined?, earliestDay: Date, now: Date, calendar: Calendar) -> (report: UsageReport, week: UsageWeekReport?) {
	let samples = combined?.samples ?? []
	let devices = combined?.devices ?? []
	let notes = combined?.notes ?? []
	let generatedAt = combined?.generatedAt ?? now
	switch selection {
	case .month:
		if let month { return (month.report, nil) }
		let emptyQuery = UsageQuery(start: now, end: now)
		return (UsageAnalytics.report(samples: [], devices: [], query: emptyQuery, notes: notes, generatedAt: generatedAt), nil)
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
	case .weekday(let weekday):
		let start = calendar.startOfDay(for: earliestDay)
		let query = UsageQuery(start: start, end: max(start, now))
		let report = UsageAnalytics.weekdayReport(samples: samples, devices: devices, query: query, weekday: weekday, earliestDay: start, latestDay: now, notes: notes, generatedAt: generatedAt, calendar: calendar)
		return (report, nil)
	case .weeks, .months:
		let start = calendar.startOfDay(for: earliestDay)
		let query = UsageQuery(start: start, end: max(start, now))
		return (UsageAnalytics.report(samples: samples, devices: devices, query: query, notes: notes, generatedAt: generatedAt), nil)
	}
}

private func syncedResolvedDeviceColors(devices: [DeviceInfo], syncedColors: [String: String], localColors: [String: String]) -> [String: String] {
	var resolved: [String: String] = [:]
	for device in devices {
		if let local = DeviceColorPalette.normalizeHex(localColors[device.id]) {
			resolved[device.id] = local
		} else if let synced = DeviceColorPalette.normalizeHex(syncedColors[device.id]) {
			resolved[device.id] = synced
		} else {
			resolved[device.id] = DeviceColorPalette.legacyHex(for: device.id)
		}
	}
	return resolved
}

private func syncedApplyingLocalAliases(_ aliases: [String: String], to combined: SyncedMacStore.Combined?) -> SyncedMacStore.Combined? {
	guard !aliases.isEmpty, var merged = combined else { return combined }
	for index in merged.devices.indices {
		if let alias = aliases[merged.devices[index].id] {
			merged.devices[index].name = alias
		}
	}
	for index in merged.samples.indices {
		if let alias = aliases[merged.samples[index].deviceID] {
			merged.samples[index].deviceName = alias
		}
	}
	return merged
}

@MainActor
final class SyncedUsageModel: ObservableObject {
	@Published private(set) var calendarTimeline: UsageCalendarTimeline?
	@Published private(set) var knownDevices: [DeviceInfo] = []
	@Published private(set) var deviceColors: [String: String] = [:]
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
	private let localAliases = DeviceAliasStore(url: LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("local-device-aliases.json"))
	private let localColors = DeviceColorStore(url: LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("local-device-colors.json"))
	private var policy: RetentionPolicy = .unlimited
	private var hiddenDeviceIDs: Set<String> = []
	private var monthReports: [Date: UsageMonthReport] = [:]
	private var reloadTask: Task<Void, Never>?
	private var selectionTask: Task<Void, Never>?
	private var monthTask: Task<Void, Never>?
	private var reloadGeneration = 0
	private var selectionGeneration = 0
	private var monthLoadGeneration = 0

	private func clampedMonth(_ date: Date, calendar: Calendar = .current) -> Date {
		let month = UsageCalendar.monthStart(for: date, calendar: calendar)
		return min(max(month, earliestMonthStart), latestMonthStart)
	}

	func reload(policy: RetentionPolicy, hiddenDeviceIDs: Set<String> = []) {
		self.policy = policy
		self.hiddenDeviceIDs = hiddenDeviceIDs
		reloadGeneration += 1
		selectionGeneration += 1
		monthLoadGeneration += 1
		let generation = reloadGeneration
		reloadTask?.cancel()
		selectionTask?.cancel()
		monthTask?.cancel()
		let store = SyncedMacStore.shared
		let preferredMonth = monthStart
		let preferredSelection = selection
		let localAliases = self.localAliases.aliases()
		let localColorOverrides = self.localColors.colors()
		let now = Date()
		isLoading = true
		reloadTask = Task { [weak self] in
			let output = await Task.detached(priority: .userInitiated) { () -> SyncedReloadOutput in
				let calendar = Calendar.current
				let combined = syncedApplyingLocalAliases(localAliases, to: store.combinedSnapshot(policy: policy, now: now, hiddenDeviceIDs: hiddenDeviceIDs))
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
				let samples = combined?.samples ?? []
				let devices = combined?.devices ?? []
				let notes = combined?.notes ?? []
				let generatedAt = combined?.generatedAt ?? now
				let timelineStart = UsageWeekCalendar.weekStart(for: earliestDay, calendar: calendar)
				let timelineQuery = UsageQuery(start: timelineStart, end: max(now, timelineStart))
				let timeline = UsageAnalytics.calendarTimeline(
					samples: samples,
					devices: devices,
					query: timelineQuery,
					earliestDay: earliestDay,
					latestDay: todayStart,
					notes: notes,
					generatedAt: generatedAt,
					calendar: calendar
				)
				let month = syncedMonthReport(monthStart: clampedMonth, combined: combined, now: now, calendar: calendar)
				let selected = syncedSelectedReport(selection: validated, month: month, combined: combined, earliestDay: earliestDay, now: now, calendar: calendar)
				let colors = syncedResolvedDeviceColors(devices: devices, syncedColors: combined?.deviceColors ?? [:], localColors: localColorOverrides)
				return SyncedReloadOutput(
					combined: combined,
					timeline: timeline,
					monthStart: clampedMonth,
					earliestDay: earliestDay,
					earliestMonthStart: earliestMonth,
					latestMonthStart: latestMonth,
					selection: validated,
					monthReport: month,
					selectedReport: selected.report,
					weekReport: selected.week,
					deviceColors: colors
				)
			}.value
			guard !Task.isCancelled, let self, generation == self.reloadGeneration else { return }
			self.combined = output.combined
			self.knownDevices = output.combined?.devices ?? []
			self.deviceColors = output.deviceColors
			self.calendarTimeline = output.timeline
			self.earliestDay = output.earliestDay
			self.earliestMonthStart = output.earliestMonthStart
			self.latestMonthStart = output.latestMonthStart
			self.monthReports = [output.monthStart: output.monthReport]
			if self.selection == output.selection, self.monthStart == output.monthStart {
				self.monthReport = output.monthReport
				self.selectedReport = output.selectedReport
				self.weekReport = output.weekReport
				self.isLoading = false
				self.errorMessage = nil
				return
			}
			let calendar = Calendar.current
			let currentMonth = self.clampedMonth(self.monthStart, calendar: calendar)
			let validated = syncedValidatedSelection(self.selection, monthStart: currentMonth, earliestDay: self.earliestDay, now: Date(), calendar: calendar)
			self.monthStart = currentMonth
			self.selection = validated
			if case .month = validated {
				self.applyMonthSelection(currentMonth)
			} else {
				self.updateSelectionReport()
			}
		}
	}

	private func applyMonthSelection(_ rawMonth: Date) {
		let calendar = Calendar.current
		let target = clampedMonth(rawMonth, calendar: calendar)
		monthStart = target
		selection = .month
		weekReport = nil
		selectionGeneration += 1
		selectionTask?.cancel()
		monthLoadGeneration += 1
		monthTask?.cancel()
		let generation = monthLoadGeneration
		if let cached = monthReports[target] {
			monthReport = cached
			selectedReport = cached.report
			isLoading = false
			errorMessage = nil
			return
		}
		monthReport = nil
		selectedReport = nil
		isLoading = true
		guard let combined else {
			let loaded = syncedMonthReport(monthStart: target, combined: nil, now: Date(), calendar: .current)
			monthReports[target] = loaded
			monthReport = loaded
			selectedReport = loaded.report
			isLoading = false
			errorMessage = nil
			return
		}
		let now = Date()
		monthTask = Task { [weak self] in
			let loaded = await Task.detached(priority: .userInitiated) {
				syncedMonthReport(monthStart: target, combined: combined, now: now, calendar: .current)
			}.value
			guard !Task.isCancelled, let self, generation == self.monthLoadGeneration else { return }
			self.monthReports[target] = loaded
			self.monthReport = loaded
			if case .month = self.selection, self.monthStart == target {
				self.selectedReport = loaded.report
				self.isLoading = false
				self.errorMessage = nil
			}
		}
	}

	private func updateSelectionReport() {
		selectionGeneration += 1
		let generation = selectionGeneration
		selectionTask?.cancel()
		monthLoadGeneration += 1
		monthTask?.cancel()
		isLoading = false
		guard let combined else { return }
		let currentSelection = selection
			let earliestDay = self.earliestDay
		let now = Date()
		selectionTask = Task { [weak self] in
			let output = await Task.detached(priority: .userInitiated) {
				let calendar = Calendar.current
				return syncedSelectedReport(selection: currentSelection, combined: combined, earliestDay: earliestDay, now: now, calendar: calendar)
			}.value
			guard !Task.isCancelled, let self, generation == self.selectionGeneration else { return }
			self.selectedReport = output.report
			self.weekReport = output.week
			self.isLoading = false
			self.errorMessage = nil
		}
	}

	func selectDay(_ date: Date) {
		let calendar = Calendar.current
		let now = Date()
		let day = calendar.startOfDay(for: date)
		let todayStart = calendar.startOfDay(for: now)
		guard day <= todayStart, day >= earliestDay else { return }
		guard let timeline = calendarTimeline, timeline.month(containing: day, calendar: calendar) != nil else { return }
		let targetMonth = clampedMonth(day, calendar: calendar)
		if case .day(let selected) = selection, calendar.isDate(selected, inSameDayAs: day) {
			applyMonthSelection(targetMonth)
			return
		}
		monthStart = targetMonth
		selection = .day(day)
		updateSelectionReport()
	}

	func selectWeek(_ weekStart: Date, visibleMonth: Date) {
		let calendar = Calendar.current
		let now = Date()
		let ws = UsageWeekCalendar.weekStart(for: weekStart, calendar: calendar)
		guard let timeline = calendarTimeline, let week = timeline.weeks.first(where: { calendar.isDate($0.weekStart, inSameDayAs: ws) }) else { return }
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: ws, calendar: calendar)
		guard ws <= UsageWeekCalendar.weekStart(for: now, calendar: calendar), weekEnd > earliestDay else { return }
		let hintedMonth = clampedMonth(visibleMonth, calendar: calendar)
		let hintedEnd = UsageCalendar.monthEnd(startingAt: hintedMonth, calendar: calendar)
		let targetMonth: Date
		if ws < hintedEnd, weekEnd > hintedMonth {
			targetMonth = hintedMonth
		} else {
			let owner = UsageCalendar.ownerMonthStart(for: week, calendar: calendar)
			targetMonth = clampedMonth(owner, calendar: calendar)
		}
		if case .week(let selected) = selection, calendar.isDate(selected, inSameDayAs: ws) {
			applyMonthSelection(targetMonth)
			return
		}
		monthStart = targetMonth
		selection = .week(ws)
		updateSelectionReport()
	}

	func selectWeeks() {
		if case .weeks = selection {
			goToToday()
			return
		}
		selection = .weeks
		updateSelectionReport()
	}

	func selectMonths() {
		if case .months = selection {
			goToToday()
			return
		}
		selection = .months
		updateSelectionReport()
	}

	func selectWeekday(_ weekday: Int) {
		let calendar = Calendar.current
		let now = Date()
		let start = calendar.startOfDay(for: earliestDay)
		let todayStart = calendar.startOfDay(for: now)
		guard !UsageCalendar.weekdayDates(forWeekday: weekday, from: start, through: todayStart, calendar: calendar).isEmpty else { return }
		if case .weekday(let current) = selection, current == weekday {
			if let month = UsageCalendar.majorityMonth(forWeekday: weekday, from: start, through: todayStart, calendar: calendar) {
				selectMonth(month)
			}
			return
		}
		selection = .weekday(weekday)
		updateSelectionReport()
	}

	func renameDevice(id: String, to name: String) {
		do {
			_ = try localAliases.setAlias(name, for: id)
		} catch {
			errorMessage = "Could not save device name: \(error.localizedDescription)"
			return
		}
		reload(policy: policy, hiddenDeviceIDs: hiddenDeviceIDs)
	}

	func setDeviceColor(id: String, hex: String) {
		do {
			let overrides = try localColors.setColor(hex, for: id)
			if let saved = overrides[id] {
				deviceColors[id] = saved
			}
		} catch {
			errorMessage = "Could not save device color: \(error.localizedDescription)"
		}
	}

	func selectMonth(_ month: Date) {
		let target = clampedMonth(month)
		if case .month = selection, target == monthStart {
			goToToday()
			return
		}
		applyMonthSelection(target)
	}

	func selectVisibleMonth(_ visibleMonth: Date) {
		guard case .month = selection else { return }
		let target = clampedMonth(visibleMonth)
		guard target != monthStart || monthReport == nil else { return }
		applyMonthSelection(target)
	}

	func goToToday() {
		let calendar = Calendar.current
		let now = Date()
		let today = calendar.startOfDay(for: now)
		let latest = calendarTimeline?.latestMonthStart ?? UsageCalendar.monthStart(for: now, calendar: calendar)
		monthStart = clampedMonth(latest, calendar: calendar)
		selection = .day(today)
		updateSelectionReport()
	}
}
