import SwiftUI
import LibreScreenTimeCore

struct SyncedDashboardView: View {
	@ObservedObject var sync: MacSyncController
	@StateObject private var model = SyncedUsageModel()
	@StateObject private var visibility = DeviceVisibilityModel.shared
	@State private var selectedDeviceIDs: Set<String> = []

	private var knownDeviceIDs: Set<String> {
		Set(model.knownDevices.map(\.id))
	}

	private func activeDeviceIDs() -> Set<String>? {
		guard !selectedDeviceIDs.isEmpty else { return nil }
		let valid = selectedDeviceIDs.intersection(knownDeviceIDs)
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

	private func toggleDeviceFilter(_ deviceID: String) {
		withAnimation(.snappy(duration: 0.2)) {
			if selectedDeviceIDs.contains(deviceID) {
				selectedDeviceIDs.remove(deviceID)
			} else {
				selectedDeviceIDs.insert(deviceID)
			}
		}
	}

	var body: some View {
		Group {
			if let timeline = model.calendarTimeline {
				let filteredDeviceIDs = activeDeviceIDs()
				let report = model.selectedReport
				let totalSeconds = report.map { filteredTotalSeconds($0, active: filteredDeviceIDs) } ?? 0
				let totalIsEstimate = report.map { filteredTotalIsEstimate($0, active: filteredDeviceIDs) } ?? false
				VStack(alignment: .leading, spacing: IOSDesign.sectionSpacing) {
					if !model.knownDevices.isEmpty {
						devicesSection()
					}
					averagesCard(timeline)
					IOSUsageCalendarView(
						timeline: timeline,
						selection: model.selection,
						monthStart: model.monthStart,
						earliestDay: model.earliestDay,
						now: Date(),
						selectedDeviceIDs: filteredDeviceIDs,
						selectedTotalSeconds: totalSeconds,
						selectedTotalIsEstimate: totalIsEstimate,
						onSelectWeekday: { model.selectWeekday($0) },
						onSelectWeeks: { model.selectWeeks() },
						onSelectMonths: { model.selectMonths() },
						onSelectDay: { model.selectDay($0) },
						onSelectWeek: { weekStart, visibleMonth in model.selectWeek(weekStart, visibleMonth: visibleMonth) },
						onSelectMonth: { model.selectMonth($0) },
						onVisibleMonthChange: { model.selectVisibleMonth($0) },
						onToday: { model.goToToday() }
					)
					if let report = model.selectedReport {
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

	private func averagesCard(_ timeline: UsageCalendarTimeline) -> some View {
		let active = activeDeviceIDs()
		let averages = timeline.periodAverages(from: model.earliestDay, through: Date(), selectedDeviceIDs: active, calendar: .current)
		return IOSCard {
			HStack(alignment: .top, spacing: 0) {
				averageColumn("Monthly average", seconds: averages.monthlySeconds)
				averageColumn("Weekly average", seconds: averages.weeklySeconds)
				averageColumn("Daily average", seconds: averages.dailySeconds)
			}
		}
	}

	private func wrappedAverageTitle(_ title: String) -> String {
		let words = title.split(separator: " ")
		guard words.count > 1, let last = words.last, last.lowercased() == "average" else { return title }
		return words.dropLast().joined(separator: " ") + "\n" + last
	}

	private func averageColumn(_ title: String, seconds: Double) -> some View {
		VStack(alignment: .center, spacing: 4) {
			Text(wrappedAverageTitle(title))
				.font(.caption2.weight(.medium))
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.lineLimit(2)
				.fixedSize(horizontal: false, vertical: true)
			Text(IOSFormat.duration(seconds))
				.font(.system(size: 18, weight: .bold, design: .rounded))
				.monospacedDigit()
				.lineLimit(1)
				.minimumScaleFactor(0.7)
		}
		.multilineTextAlignment(.center)
		.frame(maxWidth: .infinity, alignment: .center)
	}

	private func devicesSection() -> some View {
		let active = activeDeviceIDs()
		return HStack(alignment: .top, spacing: 10) {
			ForEach(model.knownDevices) { device in
				IOSDeviceCard(
					device: device,
					colorHex: DeviceColor.hex(for: device.id, colors: model.deviceColors),
					isSelected: selectedDeviceIDs.isEmpty || selectedDeviceIDs.contains(device.id),
					isActive: active?.contains(device.id) ?? false,
					onToggle: { toggleDeviceFilter(device.id) },
					onRename: { model.renameDevice(id: device.id, to: $0) },
					onSelectColor: { model.setDeviceColor(id: device.id, hex: $0) },
					onHide: { withAnimation(.snappy(duration: 0.2)) { visibility.hide(device.id) } }
				)
			}
		}
		.frame(maxWidth: .infinity, alignment: .center)
	}

	@ViewBuilder
	private func applicationsSection(report: UsageReport) -> some View {
		let active = activeDeviceIDs()
		let displayed = displayedItems(report.applications, selectedDeviceIDs: active)
		if !displayed.items.isEmpty {
			VStack(alignment: .leading, spacing: 10) {
				IOSSectionTitle(title: "Applications")
				IOSCard {
					VStack(alignment: .leading, spacing: 14) {
						ForEach(displayed.items) { item in
							IOSUsageBarRow(item: item, detail: item.identifier, maximum: displayed.maximum, devices: report.devices, selectedDeviceIDs: active, deviceColors: model.deviceColors)
						}
					}
				}
			}
		}
	}

	@ViewBuilder
	private func applicationsAndWebsites(report: UsageReport) -> some View {
		let active = activeDeviceIDs()
		let hasApplications = !displayedItems(report.applications, selectedDeviceIDs: active).items.isEmpty
		if hasApplications {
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
		} else {
			websitesSection(report: report)
		}
	}

	@ViewBuilder
	private func websitesSection(report: UsageReport) -> some View {
		let active = activeDeviceIDs()
		let displayed = displayedItems(report.websites, selectedDeviceIDs: active)
		VStack(alignment: .leading, spacing: 10) {
			IOSSectionTitle(title: "Websites")
			IOSCard {
				if displayed.items.isEmpty {
					VStack(alignment: .leading, spacing: 6) {
						Text("No website data for this selection.")
							.font(.subheadline)
							.foregroundStyle(.secondary)
						Text("iOS websites and non-Safari websites are not yet trackable.")
							.font(.caption)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					.frame(maxWidth: .infinity, alignment: .leading)
				} else {
					VStack(alignment: .leading, spacing: 14) {
						ForEach(displayed.items) { item in
							IOSUsageBarRow(item: item, detail: nil, maximum: displayed.maximum, devices: report.devices, selectedDeviceIDs: active, deviceColors: model.deviceColors)
						}
					}
				}
			}
		}
	}
}

private struct IOSDeviceCard: View {
	let device: DeviceInfo
	let colorHex: String
	let isSelected: Bool
	let isActive: Bool
	let onToggle: () -> Void
	let onRename: (String) -> Void
	let onSelectColor: (String) -> Void
	let onHide: () -> Void

	@State private var isRenaming = false
	@State private var showColorPicker = false
	@State private var draftName = ""
	@State private var renameGeneration = 0
	@FocusState private var nameFocused: Bool

	private func colorBadge(_ color: Color) -> some View {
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
		.frame(width: 16, height: 20)
		.allowsHitTesting(false)
	}

	private func platformIcon(_ color: Color) -> some View {
		Image(systemName: platformSymbol(for: device.platform))
			.font(.system(size: 15, weight: .medium))
			.foregroundStyle(color)
			.frame(width: 20, height: 20)
			.allowsHitTesting(false)
	}

	private var platformLabel: some View {
		Text(device.platform)
			.font(.caption2.weight(.medium))
			.foregroundStyle(.secondary)
			.lineLimit(1)
			.allowsHitTesting(false)
	}

	private var nameLabel: some View {
		Text(device.name)
			.font(.subheadline.weight(.semibold))
			.foregroundStyle(.primary)
			.lineLimit(1)
			.minimumScaleFactor(0.7)
			.multilineTextAlignment(.leading)
			.allowsHitTesting(false)
	}

	private var renameField: some View {
		TextField("Device name", text: $draftName)
			.font(.subheadline.weight(.semibold))
			.textInputAutocapitalization(.words)
			.autocorrectionDisabled()
			.submitLabel(.done)
			.focused($nameFocused)
			.id(renameGeneration)
			.onSubmit { commitRename() }
			.onChange(of: nameFocused) { _, focused in
				if !focused, isRenaming { cancelRename() }
			}
			.onAppear {
				DispatchQueue.main.async {
					if isRenaming { nameFocused = true }
				}
			}
	}

	private func startRename() {
		let wasRenaming = isRenaming
		if wasRenaming {
			nameFocused = false
			isRenaming = false
			DispatchQueue.main.async {
				draftName = device.name
				renameGeneration += 1
				isRenaming = true
			}
		} else {
			draftName = device.name
			renameGeneration += 1
			isRenaming = true
		}
	}

	private func commitRename() {
		let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
		isRenaming = false
		nameFocused = false
		if !trimmed.isEmpty, trimmed != device.name {
			onRename(trimmed)
		}
	}

	private func cancelRename() {
		isRenaming = false
		nameFocused = false
		draftName = device.name
	}

	@ViewBuilder
	private func cardContent(color: Color) -> some View {
		let badge = colorBadge(color)
		let icon = platformIcon(color)
		ZStack(alignment: .leading) {
			if isActive {
				Rectangle().fill(color.opacity(0.14))
			}
			Group {
				if isRenaming {
					VStack(alignment: .leading, spacing: 6) {
						HStack(spacing: 6) {
							badge
							icon
							Spacer(minLength: 8)
							platformLabel
						}
						renameField
					}
				} else {
					ViewThatFits(in: .horizontal) {
						HStack(spacing: 6) {
							badge
							icon
							HStack(alignment: .firstTextBaseline, spacing: 6) {
								nameLabel
								platformLabel
							}
						}
						VStack(alignment: .leading, spacing: 6) {
							HStack(spacing: 6) {
								badge
								icon
								Spacer(minLength: 8)
								platformLabel
							}
							nameLabel
						}
					}
				}
			}
			.padding(.horizontal, 10)
			.padding(.vertical, 10)
		}
		.contentShape(Rectangle())
	}

	var body: some View {
		let color = DeviceColor.color(hex: colorHex)
		return Group {
			if isRenaming {
				cardContent(color: color)
			} else {
				cardContent(color: color)
					.onTapGesture {
						onToggle()
					}
			}
		}
		.background(Color(.secondarySystemGroupedBackground))
		.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
		.overlay {
			RoundedRectangle(cornerRadius: 16, style: .continuous)
				.strokeBorder(isActive ? Color.accentColor : Color.primary.opacity(0.07), lineWidth: isActive ? 2 : 0.75)
		}
		.contextMenu {
			Button {
				startRename()
			} label: {
				Label("Rename", systemImage: "pencil")
			}
			Button {
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
					showColorPicker = true
				}
			} label: {
				Label("Choose Device Color", systemImage: "paintpalette")
			}
			Button(role: .destructive) {
				onHide()
			} label: {
				Label("Hide \(device.name)", systemImage: "eye.slash")
			}
		}
		.popover(isPresented: $showColorPicker, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
			DeviceColorSwatchPicker(deviceName: device.name, selectedHex: colorHex) { hex in
				onSelectColor(hex)
				showColorPicker = false
			}
			.presentationCompactAdaptation(.popover)
		}
		.accessibilityElement(children: .combine)
		.accessibilityLabel(device.name)
		.accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
		.accessibilityHint(isSelected ? "Removes this device from the filter" : "Filters heatmap, bars, and totals to this device")
		.accessibilityAction {
			if isRenaming {
				cancelRename()
			} else {
				onToggle()
			}
		}
		.accessibilityAction(named: "Rename") { startRename() }
		.accessibilityAction(named: "Choose Device Color") {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { showColorPicker = true }
		}
		.accessibilityAction(named: "Hide") { onHide() }
	}
}

private struct IOSUsageBarRow: View {
	let item: UsageItem
	let detail: String?
	let maximum: Double
	let devices: [DeviceUsage]
	let selectedDeviceIDs: Set<String>?
	let deviceColors: [String: String]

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
									.fill(DeviceColor.color(for: segment.deviceID, colors: deviceColors))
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
