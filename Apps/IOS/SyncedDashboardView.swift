import SwiftUI
import LibreScreenTimeCore

struct SyncedDashboardView: View {
	@ObservedObject var sync: MacSyncController
	@StateObject private var model = SyncedUsageModel()
	@StateObject private var visibility = DeviceVisibilityModel.shared
	@State private var selectedDeviceIDs: Set<String> = []

	private func activeDeviceIDs(in report: UsageReport) -> Set<String>? {
		guard !selectedDeviceIDs.isEmpty else { return nil }
		let valid = selectedDeviceIDs.intersection(Set(report.devices.map(\.deviceID)))
		return valid.isEmpty ? nil : valid
	}

	private func itemSeconds(_ item: UsageItem, for deviceIDs: Set<String>?) -> Double {
		guard let deviceIDs else { return item.seconds }
		return deviceIDs.reduce(0) { $0 + (item.deviceSeconds[$1] ?? 0) }
	}

	private func displayedItems(_ items: [UsageItem], selectedDeviceIDs: Set<String>?) -> (items: [UsageItem], maximum: Double) {
		guard let selectedDeviceIDs else {
			return (Array(items.prefix(12)), items.first?.seconds ?? 1)
		}
		let filtered = items.filter { itemSeconds($0, for: selectedDeviceIDs) > 0 }
			.sorted { lhs, rhs in
				let leftSeconds = itemSeconds(lhs, for: selectedDeviceIDs)
				let rightSeconds = itemSeconds(rhs, for: selectedDeviceIDs)
				if leftSeconds != rightSeconds { return leftSeconds > rightSeconds }
				return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
			}
		let top = filtered.first.map { itemSeconds($0, for: selectedDeviceIDs) } ?? 1
		return (Array(filtered.prefix(12)), top > 0 ? top : 1)
	}

	private func filteredTotalSeconds(_ report: UsageReport, active: Set<String>?) -> Double {
		guard let active else { return report.totalSeconds }
		return report.devices.filter { active.contains($0.deviceID) }.reduce(0) { $0 + $1.seconds }
	}

	private func filteredTotalIsEstimate(_ report: UsageReport, active: Set<String>?) -> Bool {
		guard let active else { return report.totalIsEstimate }
		return report.devices.contains { active.contains($0.deviceID) && $0.isEstimate }
	}

	private func filterDescription(_ report: UsageReport, active: Set<String>?) -> String? {
		guard let active else { return nil }
		let names = report.devices.filter { active.contains($0.deviceID) }.map(\.deviceName)
		return names.isEmpty ? nil : names.joined(separator: " + ")
	}

	private func toggleDeviceFilter(_ deviceID: String) {
		withAnimation(.snappy(duration: 0.2)) {
			if selectedDeviceIDs.contains(deviceID) {
				selectedDeviceIDs.remove(deviceID)
			} else {
				selectedDeviceIDs.insert(deviceID)
			}
		}
	}

	private func summaryTitle() -> String {
		let now = Date()
		let calendar = Calendar.current
		switch model.selection {
		case .day(let date):
			if calendar.isDate(date, inSameDayAs: now) { return "Today" }
			return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
		case .week(let weekStart):
			return "Week \(UsageCalendar.weekNumber(for: weekStart, calendar: calendar))"
		case .month:
			return UsageCalendar.monthLabel(startingAt: model.monthStart, calendar: calendar)
		}
	}

	private func summaryRangeText(_ report: UsageReport) -> String {
		let calendar = Calendar.current
		let now = Date()
		switch model.selection {
		case .day(let date):
			if calendar.isDate(date, inSameDayAs: now) {
				return "since \(report.rangeStart.formatted(date: .omitted, time: .shortened))"
			}
			return "full day"
		case .week(let weekStart):
			return UsageWeekCalendar.rangeLabel(startingAt: weekStart, calendar: calendar)
		case .month:
			return "month totals"
		}
	}

	private func averageInfo(_ report: UsageReport, active: Set<String>?) -> (seconds: Double, divisor: Int)? {
		let now = Date()
		switch model.selection {
		case .week(let weekStart):
			guard let week = model.weekReport else { return nil }
			let divisor = max(1, UsageWeekCalendar.averageDivisor(weekStart: weekStart, now: now))
			return (week.averageSeconds(selectedDeviceIDs: active, now: now), divisor)
		case .month:
			guard let month = model.monthReport else { return nil }
			let divisor = max(1, UsageCalendar.elapsedDayCount(monthStart: month.monthStart, now: now))
			return (month.averageSeconds(selectedDeviceIDs: active, now: now), divisor)
		case .day:
			return nil
		}
	}

	var body: some View {
		Group {
			if let timeline = model.calendarTimeline {
				VStack(alignment: .leading, spacing: IOSDesign.sectionSpacing) {
					IOSUsageCalendarView(
						timeline: timeline,
						selection: model.selection,
						monthStart: model.monthStart,
						earliestDay: model.earliestDay,
						now: Date(),
						onSelectDay: { model.selectDay($0) },
						onSelectWeek: { weekStart, visibleMonth in model.selectWeek(weekStart, visibleMonth: visibleMonth) },
						onSelectMonth: { model.selectMonth($0) },
						onVisibleMonthChange: { model.selectVisibleMonth($0) },
						onToday: { model.goToToday() }
					)
					if let report = model.selectedReport {
						summaryCard(report: report)
						if case .week = model.selection, let week = model.weekReport {
							weeklyChartSection(week, report: report)
						}
						if !report.devices.isEmpty { devicesSection(report: report) }
						applicationsAndWebsites(report: report)
					} else if let error = model.errorMessage {
						IOSCard {
							Text(error)
								.font(.caption)
								.foregroundStyle(.secondary)
								.fixedSize(horizontal: false, vertical: true)
						}
					} else {
						IOSCard {
							HStack(spacing: 10) {
								ProgressView().controlSize(.small)
								Text("Updating totals…")
									.font(.subheadline)
									.foregroundStyle(.secondary)
							}
						}
					}
				}
			} else if let error = model.errorMessage {
				IOSCard {
					Text(error)
						.font(.caption)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
			} else {
				IOSCard {
					HStack(spacing: 10) {
						ProgressView().controlSize(.small)
						Text("Loading synced Screen Time…")
							.font(.subheadline)
							.foregroundStyle(.secondary)
					}
				}
			}
		}
		.task { model.reload(policy: sync.retentionSetting.policy, hiddenDeviceIDs: visibility.hiddenDeviceIDs) }
		.onChange(of: sync.dataVersion) { _, _ in model.reload(policy: sync.retentionSetting.policy, hiddenDeviceIDs: visibility.hiddenDeviceIDs) }
		.onChange(of: sync.retentionSetting) { _, _ in model.reload(policy: sync.retentionSetting.policy, hiddenDeviceIDs: visibility.hiddenDeviceIDs) }
		.onChange(of: visibility.hiddenDeviceIDs) { _, _ in model.reload(policy: sync.retentionSetting.policy, hiddenDeviceIDs: visibility.hiddenDeviceIDs) }
	}

	private func summaryCard(report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let seconds = filteredTotalSeconds(report, active: active)
		let isEstimate = filteredTotalIsEstimate(report, active: active)
		let filterLabel = filterDescription(report, active: active)
		let filterText = filterLabel.map { "Showing \($0) — all applications" } ?? "All applications"
		let average = averageInfo(report, active: active)
		return IOSCard {
			VStack(alignment: .leading, spacing: 12) {
				HStack(alignment: .center, spacing: 10) {
					Label("Synced from Mac", systemImage: "laptopcomputer.and.iphone")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.secondary)
					Spacer(minLength: 8)
					refreshButton
				}
				Text(summaryTitle())
					.font(.headline)
					.foregroundStyle(.secondary)
				HStack(alignment: .firstTextBaseline, spacing: 8) {
					Text(IOSFormat.duration(seconds))
						.font(.system(size: 44, weight: .bold, design: .rounded))
						.monospacedDigit()
						.lineLimit(1)
						.minimumScaleFactor(0.65)
					if isEstimate {
						IOSBadge(text: "estimate", color: .orange)
					}
				}
				if let average {
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Text("Daily average")
							.font(.footnote)
							.foregroundStyle(.secondary)
						Text(IOSFormat.duration(average.seconds))
							.font(.footnote.weight(.semibold))
							.monospacedDigit()
						Text("across \(average.divisor) day\(average.divisor == 1 ? "" : "s")")
							.font(.footnote)
							.foregroundStyle(.secondary)
						Spacer(minLength: 0)
					}
				}
				Text("\(filterText) — \(summaryRangeText(report))")
					.font(.footnote)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				if model.monthStart != model.latestMonthStart || !(calendarIsTodaySelected()) {
					Text(model.isLoading ? "Updating…" : "Scroll to browse months. Select a day or week number to filter; select the highlighted day or week again for month totals.")
						.font(.caption2)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
				Divider()
				VStack(alignment: .leading, spacing: 6) {
					HStack(alignment: .top, spacing: 8) {
						Image(systemName: "lock.shield")
							.font(.caption)
							.foregroundStyle(.secondary)
							.frame(width: 16)
						Text("Last synced \(report.generatedAt.formatted(date: .abbreviated, time: .shortened)). Data stays encrypted in transit.")
							.font(.caption2)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					if let message = sync.statusMessage {
						HStack(alignment: .top, spacing: 8) {
							Image(systemName: "info.circle")
								.font(.caption)
								.foregroundStyle(.secondary)
								.frame(width: 16)
							Text(message)
								.font(.caption2)
								.foregroundStyle(.secondary)
								.fixedSize(horizontal: false, vertical: true)
						}
					}
				}
			}
		}
	}

	private func calendarIsTodaySelected() -> Bool {
		guard case .day(let date) = model.selection else { return false }
		return Calendar.current.isDateInToday(date)
	}

	private var refreshButton: some View {
		Button {
			Task { _ = await sync.refreshAll() }
		} label: {
			HStack(spacing: 6) {
				if sync.isSyncing {
					ProgressView().controlSize(.mini)
				} else {
					Image(systemName: "arrow.clockwise")
				}
				Text(sync.isSyncing ? "Syncing" : "Refresh")
			}
			.font(.footnote.weight(.semibold))
		}
		.buttonStyle(.bordered)
		.controlSize(.small)
		.disabled(sync.isSyncing)
	}

	private func weeklyChartSection(_ week: UsageWeekReport, report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let selected = selectedDeviceIDs.isEmpty ? nil : selectedDeviceIDs
		let average = week.averageSeconds(selectedDeviceIDs: active, now: Date())
		return VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Daily Usage", detail: "Average \(IOSFormat.duration(average))")
			IOSCard {
				WeeklyUsageChart(
					weekStart: week.weekStart,
					days: week.days,
					devices: report.devices,
					selectedDeviceIDs: selected,
					previewDeviceID: nil,
					averageSeconds: average,
					now: Date(),
					height: 190
				)
			}
		}
	}

	private func devicesSection(report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let detail = active == nil ? "Tap to filter. Swipe left to hide." : "Filter active. Swipe left to hide."
		return VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Devices", detail: detail)
			IOSCard(padding: 0) {
				VStack(spacing: 0) {
					ForEach(Array(report.devices.enumerated()), id: \.element.id) { index, device in
						IOSDeviceRow(
							device: device,
							isSelected: selectedDeviceIDs.contains(device.deviceID),
							isActive: active?.contains(device.deviceID) ?? false,
							onToggle: { toggleDeviceFilter(device.deviceID) },
							onHide: { withAnimation(.snappy(duration: 0.2)) { visibility.hide(device.deviceID) } }
						)
						if index < report.devices.count - 1 {
							Divider()
						}
					}
				}
			}
		}
	}

	@ViewBuilder
	private func applicationsSection(report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let displayed = displayedItems(report.applications, selectedDeviceIDs: active)
		if !displayed.items.isEmpty {
			VStack(alignment: .leading, spacing: 10) {
				IOSSectionTitle(title: "Applications")
				IOSCard {
					VStack(alignment: .leading, spacing: 14) {
						ForEach(displayed.items) { item in
							IOSUsageBarRow(item: item, detail: item.identifier, maximum: displayed.maximum, devices: report.devices, selectedDeviceIDs: active)
						}
					}
				}
			}
		}
	}

	@ViewBuilder
	private func applicationsAndWebsites(report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let hasApplications = !displayedItems(report.applications, selectedDeviceIDs: active).items.isEmpty
		let hasWebsites = !displayedItems(report.websites, selectedDeviceIDs: active).items.isEmpty
		if hasApplications && hasWebsites {
			ViewThatFits(in: .horizontal) {
				HStack(alignment: .top, spacing: 16) {
					applicationsSection(report: report)
						.frame(minWidth: 300, maxWidth: .infinity, alignment: .topLeading)
					websitesSection(report: report)
						.frame(minWidth: 300, maxWidth: .infinity, alignment: .topLeading)
				}
				VStack(alignment: .leading, spacing: IOSDesign.sectionSpacing) {
					applicationsSection(report: report)
					websitesSection(report: report)
				}
			}
		} else if hasApplications {
			applicationsSection(report: report)
		} else if hasWebsites {
			websitesSection(report: report)
		}
	}

	@ViewBuilder
	private func websitesSection(report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let displayed = displayedItems(report.websites, selectedDeviceIDs: active)
		if !displayed.items.isEmpty {
			VStack(alignment: .leading, spacing: 10) {
				IOSSectionTitle(title: "Websites")
				IOSCard {
					VStack(alignment: .leading, spacing: 14) {
						ForEach(displayed.items) { item in
							IOSUsageBarRow(item: item, detail: nil, maximum: displayed.maximum, devices: report.devices, selectedDeviceIDs: active)
						}
					}
				}
			}
		}
	}
}

private struct IOSDeviceRow: View {
	let device: DeviceUsage
	let isSelected: Bool
	let isActive: Bool
	let onToggle: () -> Void
	let onHide: () -> Void

	@State private var offset: CGFloat = 0
	private let hideWidth: CGFloat = 84

	var body: some View {
		let color = DeviceColor.color(for: device.deviceID)
		ZStack(alignment: .trailing) {
			Button {
				withAnimation(.snappy(duration: 0.18)) { offset = 0 }
				onHide()
			} label: {
				VStack(spacing: 3) {
					Image(systemName: "eye.slash")
						.font(.footnote.weight(.semibold))
					Text("Hide")
						.font(.caption2.weight(.semibold))
				}
				.foregroundStyle(.white)
				.frame(width: hideWidth)
				.frame(maxHeight: .infinity)
				.background(Color.red)
			}
			.buttonStyle(.plain)
			.accessibilityLabel("Hide \(device.deviceName)")
			ZStack(alignment: .leading) {
				if isActive {
					Rectangle().fill(color.opacity(0.12))
				}
				HStack(spacing: 6) {
					ZStack {
						Circle()
							.fill(color)
							.frame(width: 14, height: 14)
						if isSelected {
							Image(systemName: "checkmark")
								.font(.system(size: 8, weight: .bold))
								.foregroundStyle(.white)
						}
					}
					.frame(width: 16, height: 24)
					Image(systemName: platformSymbol(for: device.platform))
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(color)
						.frame(width: 22, height: 24)
					VStack(alignment: .leading, spacing: 2) {
						Text(device.deviceName)
							.font(.body.weight(.medium))
							.foregroundStyle(.primary)
							.lineLimit(1)
							.minimumScaleFactor(0.8)
							.multilineTextAlignment(.leading)
						Text(device.platform + (device.isEstimate ? " · estimate" : ""))
							.font(.caption)
							.foregroundStyle(.secondary)
							.lineLimit(1)
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					Spacer(minLength: 4)
					Text(IOSFormat.duration(device.seconds))
						.font(.subheadline.weight(.semibold))
						.monospacedDigit()
						.foregroundStyle(.primary)
						.lineLimit(1)
						.layoutPriority(1)
				}
				.padding(.horizontal, 12)
				.padding(.vertical, 11)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.contentShape(Rectangle())
			.background(Color(.secondarySystemGroupedBackground))
			.offset(x: offset)
			.onTapGesture {
				if offset < 0 {
					withAnimation(.snappy(duration: 0.18)) { offset = 0 }
				} else {
					onToggle()
				}
			}
			.simultaneousGesture(
				DragGesture(minimumDistance: 18)
					.onChanged { value in
						guard abs(value.translation.width) > abs(value.translation.height) else { return }
						let translation = value.translation.width
						if translation < 0 {
							offset = max(-hideWidth, translation)
						} else if offset < 0 {
							offset = min(0, -hideWidth + translation)
						}
					}
					.onEnded { value in
						let translation = value.translation.width
						let predicted = value.predictedEndTranslation.width
						if translation < -hideWidth * 1.05 || predicted < -hideWidth * 1.55 {
							withAnimation(.snappy(duration: 0.18)) { offset = 0 }
							onHide()
						} else if offset < -hideWidth * 0.4 {
							withAnimation(.snappy(duration: 0.2)) { offset = -hideWidth }
						} else {
							withAnimation(.snappy(duration: 0.2)) { offset = 0 }
						}
					}
			)
			.accessibilityElement(children: .combine)
			.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
			.accessibilityHint(isSelected ? "Removes this device from the filter" : "Filters bars and totals to this device")
			.accessibilityAction(named: "Hide") { onHide() }
		}
		.clipped()
		.background(Color(.secondarySystemGroupedBackground))
	}
}

private struct IOSUsageBarRow: View {
	let item: UsageItem
	let detail: String?
	let maximum: Double
	let devices: [DeviceUsage]
	let selectedDeviceIDs: Set<String>?

	private var segments: [(deviceID: String, seconds: Double)] {
		let order = Dictionary(uniqueKeysWithValues: devices.enumerated().map { ($0.element.deviceID, $0.offset) })
		let entries = item.deviceSeconds.filter { entry in
			entry.value > 0 && (selectedDeviceIDs == nil || selectedDeviceIDs?.contains(entry.key) == true)
		}.map { (deviceID: $0.key, seconds: $0.value) }
		return entries.sorted { lhs, rhs in
			let leftOrder = order[lhs.deviceID] ?? Int.max
			let rightOrder = order[rhs.deviceID] ?? Int.max
			if leftOrder != rightOrder { return leftOrder < rightOrder }
			return lhs.deviceID < rhs.deviceID
		}
	}

	private var displayedSeconds: Double {
		if let selectedDeviceIDs {
			return selectedDeviceIDs.reduce(0) { $0 + (item.deviceSeconds[$1] ?? 0) }
		}
		return item.seconds
	}

	private var barSeconds: Double {
		selectedDeviceIDs == nil ? item.seconds : displayedSeconds
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				VStack(alignment: .leading, spacing: 2) {
					Text(item.name)
						.font(.subheadline.weight(.medium))
						.foregroundStyle(.primary)
						.lineLimit(1)
					if let detail, detail != item.name {
						Text(detail)
							.font(.caption2)
							.foregroundStyle(.secondary)
							.lineLimit(1)
							.truncationMode(.middle)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				Text(IOSFormat.duration(displayedSeconds))
					.font(.subheadline.weight(.semibold))
					.monospacedDigit()
					.foregroundStyle(.primary)
					.lineLimit(1)
					.layoutPriority(1)
			}
			GeometryReader { geometry in
				let barWidth = max(4, geometry.size.width * CGFloat(maximum > 0 ? barSeconds / maximum : 0))
				ZStack(alignment: .leading) {
					RoundedRectangle(cornerRadius: 4).fill(Color(.tertiarySystemFill))
					if segments.isEmpty {
						RoundedRectangle(cornerRadius: 4)
							.fill(ScreenTimePalette.danger)
							.frame(width: barWidth)
					} else {
						HStack(spacing: 0) {
							ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
								let fraction = barSeconds > 0 ? segment.seconds / barSeconds : 0
								Rectangle()
									.fill(DeviceColor.color(for: segment.deviceID))
									.frame(width: max(1, barWidth * CGFloat(fraction)))
							}
						}
						.frame(width: barWidth, alignment: .leading)
						.clipShape(RoundedRectangle(cornerRadius: 4))
					}
				}
			}
			.frame(height: 8)
		}
		.accessibilityElement(children: .combine)
		.accessibilityLabel("\(item.name), \(IOSFormat.duration(displayedSeconds))")
	}
}
