import SwiftUI
import AppKit
import LibreScreenTimeCore

struct ContentView: View {
	@EnvironmentObject var model: AppModel
	@State private var hoverPreviewDeviceID: String?
	@State private var clickedDeviceIDs: Set<String> = []
	@State private var hoverPreviewTask: Task<Void, Never>?
	@State private var hoverRowID: String?
	@State private var hoverPreviewActive = false
	@Namespace private var tabNamespace

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 20) {
				switch model.selectedTab {
				case .usage:
					usageContent
				case .macSync:
					macSyncContent
				case .settings:
					settingsContent
				}
			}
			.padding(.horizontal, 24)
			.padding(.top, 8)
			.padding(.bottom, 72)
			.background(OverlayScrollerConfigurator().frame(width: 0, height: 0))
		}
		.overlay(alignment: .bottom) {
			bottomTabBar
				.padding(.bottom, 16)
		}
		.toolbar {
			ToolbarItemGroup {
				Button {
					Task { await model.refresh() }
				} label: {
					Label("Refresh", systemImage: "arrow.clockwise")
				}
				.disabled(model.isLoading)
			}
		}
	}

	private var bottomTabBar: some View {
		GlassEffectContainer(spacing: 16) {
			HStack(spacing: 4) {
				ForEach(MacAppTab.allCases) { tab in
					let selected = model.selectedTab == tab
					Button {
						withAnimation(.snappy(duration: 0.25)) {
							model.selectedTab = tab
						}
					} label: {
						VStack(spacing: 3) {
							Image(systemName: tab.systemImage)
								.font(.system(size: 15, weight: .semibold))
								.frame(height: 18)
							Text(tab.title)
								.font(.caption2.weight(.semibold))
								.lineLimit(1)
						}
						.foregroundStyle(selected ? Color.accentColor : Color.primary.opacity(0.82))
						.frame(width: 86, height: 48)
						.background {
							if selected {
								Capsule()
									.fill(Color.accentColor.opacity(0.16))
									.matchedGeometryEffect(id: "selected-tab", in: tabNamespace)
							}
						}
						.contentShape(Capsule())
					}
					.buttonStyle(.plain)
					.accessibilityLabel(tab.title)
					.accessibilityAddTraits(selected ? .isSelected : [])
				}
			}
			.padding(6)
			.glassEffect(.regular.interactive(), in: Capsule())
		}
		.shadow(color: .black.opacity(0.12), radius: 10, y: 4)
	}

	@ViewBuilder
	private var usageContent: some View {
		header
		if model.needsPermissionSetup {
			permissionsCard
		} else if let error = model.errorMessage {
			errorCard(error)
		}
		if let timeline = model.calendarTimeline {
			calendarCard(timeline)
		}
		if let report = model.report {
			summary(report)
			if case .week = model.selection, let week = model.weekReport {
				weeklyChartCard(week, report: report)
			}
			if !report.devices.isEmpty { devicesSection(report) }
			applicationsAndWebsites(report)
		}
	}

	private var macSyncHeader: some View {
		HStack(alignment: .firstTextBaseline) {
			VStack(alignment: .leading, spacing: 4) {
				Text("Mac Sync")
					.font(.largeTitle.bold())
				Text("Pair with iPhone over Bonjour and encrypted local sync.")
					.foregroundStyle(.secondary)
			}
			Spacer()
			if let updated = model.lastUpdated {
				Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}

	@ViewBuilder
	private var macSyncContent: some View {
		macSyncHeader
		syncSection
	}

	private var settingsHeader: some View {
		HStack(alignment: .firstTextBaseline) {
			VStack(alignment: .leading, spacing: 4) {
				Text("Settings")
					.font(.largeTitle.bold())
				Text("History retention, hidden devices, automation, and data sources.")
					.foregroundStyle(.secondary)
			}
			Spacer()
			if let updated = model.lastUpdated {
				Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}

	@ViewBuilder
	private var settingsContent: some View {
		settingsHeader
		retentionSection
		hiddenDevicesSection
		automationSection
		sourcesSection
	}

	private var header: some View {
		HStack(alignment: .firstTextBaseline) {
			VStack(alignment: .leading, spacing: 4) {
				Text("Usage")
					.font(.largeTitle.bold())
				Text("Screen Time observations from this Mac and synced devices.")
					.foregroundStyle(.secondary)
			}
			Spacer()
			if let updated = model.lastUpdated {
				Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
		}
	}

	private func calendarCard(_ timeline: UsageCalendarTimeline) -> some View {
		MacUsageCalendarView(
			timeline: timeline,
			selection: model.selection,
			monthStart: model.calendarMonthStart,
			earliestDay: model.earliestDay,
			now: Date(),
			onSelectDay: { date in Task { await model.selectDay(date) } },
			onSelectWeek: { weekStart, visibleMonth in Task { await model.selectWeek(weekStart, visibleMonth: visibleMonth) } },
			onSelectMonth: { month in Task { await model.selectMonth(month) } },
			onVisibleMonthChange: { month in Task { await model.selectVisibleMonth(month) } },
			onToday: { Task { await model.goToToday() } }
		)
	}

	private var permissionsCard: some View {
		VStack(alignment: .leading, spacing: 12) {
			Label("Folder access needed", systemImage: "folder.badge.plus")
				.font(.headline)
			Text("Libre Screen Time reads Screen Time from two folders only. Grant these folders to Libre Screen Time.app in Files & Folders, not to a terminal. Do not grant Full Disk Access.")
				.fixedSize(horizontal: false, vertical: true)
			Text("Click a folder below to copy its path for the folder picker.")
				.font(.caption)
				.foregroundStyle(.secondary)
			VStack(alignment: .leading, spacing: 8) {
				ForEach(model.folders) { folder in
					PermissionFolderRow(folder: folder) { path in
						model.copyToPasteboard(path)
					}
				}
			}
			.padding(10)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))

			Text("Steps")
				.font(.callout.weight(.semibold))
			VStack(alignment: .leading, spacing: 6) {
				Text("1. Click Open Files & Folders.")
				Text("2. Find Libre Screen Time.app in the Files & Folders list. If it is not listed or under + > Recently Requested, click + below the list, choose Choose App…, press Command-Shift-G, paste the app path with Copy App Path, press Return, and select Libre Screen Time.app. Quit and reopen System Settings if the list looks stale.")
				Text("3. Click the info button beside Libre Screen Time.app, then click + to open the folder picker.")
				Text("4. In the folder picker press Command-Shift-G, paste a folder path copied from above, press Return, and click Add. Repeat for the other folder.")
				Text("5. Click Done. The app detects the grants and fills the report automatically.")
			}
			.font(.callout)
			Text("macOS does not let apps prefill these folders or open the folder prompt directly, and denied folder probes do not create a Recently Requested entry. The manual Choose App and folder picker steps are expected.")
				.font(.caption)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)

			HStack {
				Button("Open Files & Folders") { model.openFilesAndFoldersSettings() }
					.buttonStyle(.borderedProminent)
				Button("Copy App Path") { model.copyToPasteboard(Bundle.main.bundlePath) }
				Button("Check Again") { Task { await model.refresh() } }
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
	}

	private func errorCard(_ message: String) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			Label("Screen Time data is unavailable", systemImage: "exclamationmark.triangle")
				.font(.headline)
			Text(message)
				.textSelection(.enabled)
			HStack {
				Button("Open Files & Folders") { model.openFilesAndFoldersSettings() }
				Button("Check Again") { Task { await model.refresh() } }
			}
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
	}

	private func activeClickedDeviceIDs(in report: UsageReport) -> Set<String>? {
		guard !clickedDeviceIDs.isEmpty else { return nil }
		let valid = clickedDeviceIDs.intersection(Set(report.devices.map(\.deviceID)))
		return valid.isEmpty ? nil : valid
	}

	private func activeDeviceIDs(in report: UsageReport) -> Set<String>? {
		if let clicked = activeClickedDeviceIDs(in: report) { return clicked }
		if let hoverPreviewDeviceID, report.devices.contains(where: { $0.deviceID == hoverPreviewDeviceID }) {
			return [hoverPreviewDeviceID]
		}
		return nil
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

	private func handleDevicesHover(_ inside: Bool) {
		guard !inside else { return }
		hoverPreviewTask?.cancel()
		hoverPreviewTask = nil
		hoverPreviewDeviceID = nil
		hoverPreviewActive = false
		hoverRowID = nil
	}

	private func handleDeviceRowHover(_ deviceID: String, hovering: Bool) {
		if hovering {
			hoverRowID = deviceID
			guard clickedDeviceIDs.isEmpty else { return }
			if hoverPreviewActive {
				hoverPreviewTask?.cancel()
				hoverPreviewTask = nil
				hoverPreviewDeviceID = deviceID
				return
			}
			hoverPreviewTask?.cancel()
			hoverPreviewTask = Task { @MainActor in
				try? await Task.sleep(for: .seconds(2))
				guard !Task.isCancelled, clickedDeviceIDs.isEmpty, hoverRowID == deviceID else { return }
				hoverPreviewActive = true
				hoverPreviewDeviceID = deviceID
			}
		} else if hoverRowID == deviceID {
			hoverRowID = nil
			if !hoverPreviewActive {
				hoverPreviewTask?.cancel()
				hoverPreviewTask = nil
			}
		}
	}

	private func toggleDeviceFilter(_ deviceID: String) {
		hoverPreviewTask?.cancel()
		hoverPreviewTask = nil
		hoverPreviewDeviceID = nil
		hoverPreviewActive = false
		hoverRowID = nil
		if clickedDeviceIDs.contains(deviceID) {
			clickedDeviceIDs.remove(deviceID)
		} else {
			clickedDeviceIDs.insert(deviceID)
		}
	}

	private func averageInfo(_ report: UsageReport, active: Set<String>?) -> (seconds: Double, divisor: Int)? {
		let now = model.lastUpdated ?? Date()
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

	private func summaryTitle(_ selection: UsageCalendarSelection) -> String {
		let now = Date()
		let calendar = Calendar.current
		switch selection {
		case .day(let date):
			if calendar.isDate(date, inSameDayAs: now) { return "Today" }
			return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
		case .week(let weekStart):
			return "Week \(UsageCalendar.weekNumber(for: weekStart, calendar: calendar))"
		case .month:
			return UsageCalendar.monthLabel(startingAt: model.calendarMonthStart, calendar: calendar)
		}
	}

	private func summaryRangeText(_ selection: UsageCalendarSelection, report: UsageReport) -> String {
		let calendar = Calendar.current
		let now = Date()
		switch selection {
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

	private func summary(_ report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let seconds = filteredTotalSeconds(report, active: active)
		let isEstimate = filteredTotalIsEstimate(report, active: active)
		let filterLabel = filterDescription(report, active: active)
		let filterText = filterLabel.map { "Showing \($0) — all applications" } ?? "All applications"
		let title = summaryTitle(model.selection)
		let rangeText = summaryRangeText(model.selection, report: report)
		let average = averageInfo(report, active: active)
		let hint = clickedDeviceIDs.isEmpty ? "Click a device to filter bars and totals. Hover a device for 2 seconds to preview it." : "Device filter active. Click selected devices to clear it."
		return HStack(alignment: .center, spacing: 24) {
			VStack(alignment: .leading, spacing: 8) {
				Text(title)
					.font(.headline)
					.foregroundStyle(.secondary)
				HStack(alignment: .firstTextBaseline, spacing: 8) {
					Text(TimeSupport.formatDuration(seconds))
						.font(.system(size: 44, weight: .bold, design: .rounded))
						.monospacedDigit()
					if isEstimate {
						Text("estimate")
							.font(.caption.bold())
							.padding(.horizontal, 8)
							.padding(.vertical, 2)
							.background(.orange.opacity(0.2), in: Capsule())
					}
				}
				Text("\(filterText) — \(rangeText)")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Spacer()
			if let average {
				VStack(alignment: .trailing, spacing: 4) {
					Text("Daily average")
						.font(.caption)
						.foregroundStyle(.secondary)
					Text(TimeSupport.formatDuration(average.seconds))
						.font(.title2.bold())
						.monospacedDigit()
					Text("Across \(average.divisor) day\(average.divisor == 1 ? "" : "s")")
						.font(.caption2)
						.foregroundStyle(.secondary)
					Text(hint)
						.font(.caption)
						.foregroundStyle(.secondary)
						.frame(maxWidth: 230, alignment: .trailing)
						.multilineTextAlignment(.trailing)
				}
			} else {
				VStack(alignment: .trailing, spacing: 4) {
					Text(hint)
						.font(.caption)
						.foregroundStyle(.secondary)
					Text("Share via Shortcuts, HTTP API, or MCP.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
		}
		.padding(20)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
	}

	private func weeklyChartCard(_ week: UsageWeekReport, report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		let selected = activeClickedDeviceIDs(in: report)
		let preview = selected == nil ? hoverPreviewDeviceID : nil
		let average = averageInfo(report, active: active)?.seconds ?? 0
		return VStack(alignment: .leading, spacing: 10) {
			HStack(alignment: .firstTextBaseline) {
				Text("Daily Usage")
					.font(.title3.bold())
				Spacer()
				Text("Average \(TimeSupport.formatDuration(average))")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			WeeklyUsageChart(
				weekStart: week.weekStart,
				days: week.days,
				devices: report.devices,
				selectedDeviceIDs: selected,
				previewDeviceID: preview,
				averageSeconds: average,
				now: model.lastUpdated ?? Date(),
				height: 190
			)
		}
		.padding(16)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
	}

	private func devicesSection(_ report: UsageReport) -> some View {
		let active = activeDeviceIDs(in: report)
		return VStack(alignment: .leading, spacing: 10) {
			Text("Devices")
				.font(.title3.bold())
			VStack(spacing: 0) {
				ForEach(report.devices) { device in
					deviceRow(device, active: active)
					Divider()
				}
			}
			.onHover { inside in
				handleDevicesHover(inside)
			}
		}
	}

	private func deviceRow(_ device: DeviceUsage, active: Set<String>?) -> some View {
		let color = DeviceColor.color(for: device.deviceID)
		let isClicked = clickedDeviceIDs.contains(device.deviceID)
		let isActive = active?.contains(device.deviceID) ?? false
		return ZStack(alignment: .leading) {
			Button {
				toggleDeviceFilter(device.deviceID)
			} label: {
				RoundedRectangle(cornerRadius: 6)
					.fill(Color.clear)
					.frame(maxWidth: .infinity, maxHeight: .infinity)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.focusEffectDisabled()
			.focusable(false)
			.help(isClicked ? "Click to remove \(device.deviceName) from the filter" : "Click to filter bars and totals to \(device.deviceName)")
			if isActive {
				Rectangle()
					.fill(color.opacity(0.10))
					.allowsHitTesting(false)
			}
			HStack(alignment: .center, spacing: 10) {
				ZStack {
					Circle()
						.fill(color)
						.frame(width: 14, height: 14)
					if isClicked {
						Image(systemName: "checkmark")
							.font(.system(size: 8, weight: .bold))
							.foregroundStyle(.white)
					}
				}
				.frame(width: 18, height: 24)
				.allowsHitTesting(false)
				Image(systemName: deviceSymbol(for: device))
					.font(.system(size: 16))
					.foregroundStyle(color)
					.frame(width: 24, height: 24, alignment: .center)
					.accessibilityHidden(true)
					.allowsHitTesting(false)
				VStack(alignment: .leading, spacing: 2) {
					EditableDeviceName(text: device.deviceName) { newName in
						Task { await model.renameDevice(id: device.deviceID, to: newName) }
					}
					.fixedSize(horizontal: true, vertical: false)
					Text(device.platform + (device.isEstimate ? " · estimate" : ""))
						.font(.caption)
						.foregroundStyle(.secondary)
						.allowsHitTesting(false)
				}
				Spacer(minLength: 12)
				Text(TimeSupport.formatDuration(device.seconds))
					.monospacedDigit()
					.fontWeight(.medium)
					.allowsHitTesting(false)
			}
			.padding(.vertical, 6)
			.padding(.horizontal, 6)
		}
		.frame(minHeight: 44)
		.onHover { hovering in
			handleDeviceRowHover(device.deviceID, hovering: hovering)
		}
		.contextMenu {
			Button(role: .destructive) {
				Task { await model.hideDevice(id: device.deviceID) }
			} label: {
				Label("Hide \(device.deviceName)", systemImage: "eye.slash")
			}
		}
	}

	private func deviceSymbol(for device: DeviceUsage) -> String {
		platformSymbol(for: device.platform)
	}

	@ViewBuilder
	private func applicationsSection(_ report: UsageReport) -> some View {
		let selected = activeClickedDeviceIDs(in: report)
		let preview = selected == nil ? hoverPreviewDeviceID : nil
		let displayed = displayedItems(report.applications, selectedDeviceIDs: selected)
		if !displayed.items.isEmpty {
			VStack(alignment: .leading, spacing: 10) {
				Text("Applications")
					.font(.title3.bold())
				ForEach(displayed.items) { item in
					UsageBarRow(item: item, detail: item.identifier, maximum: displayed.maximum, devices: report.devices, selectedDeviceIDs: selected, previewDeviceID: preview)
				}
			}
		}
	}

	@ViewBuilder
	private func websitesSection(_ report: UsageReport) -> some View {
		let selected = activeClickedDeviceIDs(in: report)
		let preview = selected == nil ? hoverPreviewDeviceID : nil
		let displayed = displayedItems(report.websites, selectedDeviceIDs: selected)
		if !displayed.items.isEmpty {
			VStack(alignment: .leading, spacing: 10) {
				Text("Websites")
					.font(.title3.bold())
				ForEach(displayed.items) { item in
					UsageBarRow(item: item, detail: nil, maximum: displayed.maximum, devices: report.devices, selectedDeviceIDs: selected, previewDeviceID: preview)
				}
			}
		}
	}

	@ViewBuilder
	private func applicationsAndWebsites(_ report: UsageReport) -> some View {
		let selected = activeClickedDeviceIDs(in: report)
		let hasApplications = !displayedItems(report.applications, selectedDeviceIDs: selected).items.isEmpty
		let hasWebsites = !displayedItems(report.websites, selectedDeviceIDs: selected).items.isEmpty
		if hasApplications && hasWebsites {
			ViewThatFits(in: .horizontal) {
				HStack(alignment: .top, spacing: 24) {
					applicationsSection(report)
						.frame(minWidth: 340, maxWidth: .infinity, alignment: .topLeading)
					websitesSection(report)
						.frame(minWidth: 340, maxWidth: .infinity, alignment: .topLeading)
				}
				VStack(alignment: .leading, spacing: 20) {
					applicationsSection(report)
					websitesSection(report)
				}
			}
		} else if hasApplications {
			applicationsSection(report)
		} else if hasWebsites {
			websitesSection(report)
		}
	}

	private var syncSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("iPhone Sync")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				Toggle("Sync with iPhone over Bonjour (encrypted)", isOn: Binding(get: { model.syncEnabled }, set: { model.setSyncEnabled($0) }))
				HStack(spacing: 8) {
					Circle()
						.fill(model.syncRunning ? Color.green : Color.secondary)
						.frame(width: 8, height: 8)
					Text(model.syncRunning ? "Advertising as \(model.syncServiceName) on port \(model.syncPort)" : "iPhone sync is off")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				if let syncError = model.syncError {
					Text(syncError).foregroundStyle(.red).font(.caption)
				}
				Text("All sync traffic is end-to-end encrypted with X25519 key agreement and AES-GCM. The Mac serves only the encrypted sync endpoints, so pairing and sync are safe on public Wi-Fi. A pairing code is required for each iPhone.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				if model.syncRunning {
					if let code = model.pairingCode {
						HStack(alignment: .center, spacing: 16) {
							Text(code.code)
								.font(.system(size: 36, weight: .bold, design: .monospaced))
								.textSelection(.enabled)
							VStack(alignment: .leading, spacing: 4) {
								Text("Enter this code on the iPhone in Mac Sync within 10 minutes.")
									.font(.caption)
								Text("Expires \(code.expiresAt.formatted(date: .omitted, time: .standard)).")
									.font(.caption)
									.foregroundStyle(.secondary)
								Button("Cancel") { model.cancelPairingCode() }
							}
						}
						.padding(10)
						.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
						Button("New Pairing Code") { model.showPairingCode() }
					} else {
						Button("Show Pairing Code") { model.showPairingCode() }
					}
					if model.pairedPhones.isEmpty {
						Text("No paired iPhones yet.").font(.caption).foregroundStyle(.secondary)
					} else {
						Text("Paired iPhones").font(.callout.weight(.semibold))
						ForEach(model.pairedPhones) { phone in
							HStack {
								Image(systemName: "iphone").foregroundStyle(.secondary)
								Text(phone.name)
								Text("paired \(phone.pairedAt.formatted(date: .abbreviated, time: .shortened))")
									.font(.caption)
									.foregroundStyle(.secondary)
								Spacer()
								Button("Remove") { model.removePhone(phone) }
							}
						}
					}
				}
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
		}
	}

	private var hiddenDevicesSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Hidden Devices")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				if model.hiddenDevices.isEmpty {
					Text("No hidden devices. Right-click a device in Usage and choose Hide to hide it.")
						.font(.caption)
						.foregroundStyle(.secondary)
				} else {
					ForEach(Array(model.hiddenDevices.enumerated()), id: \.element.id) { index, device in
						if index > 0 { Divider() }
						HStack(alignment: .center, spacing: 10) {
							Image(systemName: platformSymbol(for: device.platform))
								.foregroundStyle(DeviceColor.color(for: device.id))
								.frame(width: 22)
							VStack(alignment: .leading, spacing: 2) {
								Text(device.name)
									.font(.callout.weight(.medium))
								Text(device.platform)
									.font(.caption)
									.foregroundStyle(.secondary)
							}
							Spacer()
							Button("Unhide") {
								Task { await model.unhideDevice(id: device.id) }
							}
						}
					}
				}
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
		}
	}

	private var automationSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Automation")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				Text("HTTP API and MCP")
					.font(.headline)
				Toggle("Serve HTTP API and MCP from the app", isOn: Binding(get: { model.serverEnabled }, set: { model.setServerEnabled($0) }))
				HStack {
					TextField("Port", text: $model.serverPort)
						.frame(width: 80)
						.textFieldStyle(.roundedBorder)
					TextField("Optional bearer token", text: $model.serverToken)
						.frame(maxWidth: 220)
						.textFieldStyle(.roundedBorder)
					Button("Apply") {
						if model.serverEnabled { model.startServer() }
					}
				}
				HStack(spacing: 8) {
					Circle()
						.fill(model.serverRunning ? Color.green : Color.secondary)
						.frame(width: 8, height: 8)
					Text(model.serverRunning ? "Serving at \(model.serverURL)" : "Server stopped")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				if let serverError = model.serverError {
					Text(serverError).foregroundStyle(.red).font(.caption)
				}
				Text("The server runs in the app process. It uses the folder grants of Libre Screen Time.app, so the CLI and MCP clients need no terminal file access.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				Text("curl '\(model.serverURL)/v1/usage?date=today&format=text'")
					.font(.system(.caption, design: .monospaced))
					.textSelection(.enabled)
				Button("Copy curl command") {
					model.copyToPasteboard("curl '\(model.serverURL)/v1/usage?date=today&format=text'")
				}
				Text("MCP server config (stdio, proxies to the app when it runs):")
					.font(.caption)
					.foregroundStyle(.secondary)
				Text(model.mcpConfig)
					.font(.system(.caption2, design: .monospaced))
					.textSelection(.enabled)
					.padding(8)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
				Text("HTTP MCP endpoint: \(model.serverURL)/mcp")
					.font(.system(.caption, design: .monospaced))
					.textSelection(.enabled)
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

			VStack(alignment: .leading, spacing: 8) {
				Text("Apple Shortcuts")
					.font(.headline)
				Text("Libre Screen Time provides App Intents for Shortcuts and Siri: Check Screen Time (Boolean), Get Screen Time (minutes), Get Screen Time Summary (text), and Refresh Screen Time Sync. Filter by device, applications, and websites.")
				Button("Open Shortcuts") { model.openShortcuts() }
				Text("Example: if Check Screen Time (Time Limit 2 hours) is true, turn on a Focus mode.")
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
		}
	}

	private var retentionSection: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("History Retention")
				.font(.title3.bold())
			VStack(alignment: .leading, spacing: 8) {
				HStack(alignment: .center, spacing: 12) {
					Text("Keep history")
						.font(.headline)
					Spacer()
					Picker("Keep history", selection: Binding(get: { model.retentionPolicy }, set: { policy in
						Task { await model.setRetention(policy) }
					})) {
						ForEach(RetentionPolicy.allCases) { policy in
							Text(policy.title).tag(policy)
						}
					}
					.labelsHidden()
					.frame(width: 160)
				}
				Text(model.retentionPolicy.detail)
					.font(.caption)
					.foregroundStyle(.secondary)
				Text("Limits how far back Libre Screen Time reads Screen Time history and syncs it to iPhone. Changes sync to paired iPhones on their next refresh.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
		}
	}

	private var sourcesSection: some View {
		VStack(alignment: .leading, spacing: 8) {
			Text("Sources")
				.font(.title3.bold())
			ForEach(model.sources) { source in
				HStack(alignment: .firstTextBaseline) {
					Image(systemName: source.readable ? "checkmark.circle.fill" : "xmark.circle.fill")
						.foregroundStyle(source.readable ? .green : .orange)
					VStack(alignment: .leading, spacing: 2) {
						Text(source.id).font(.callout)
						Text(source.path).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
						if !source.note.isEmpty { Text(source.note).font(.caption).foregroundStyle(.secondary) }
					}
					Spacer()
					if let count = source.recordCount {
						Text("\(count) records").font(.caption).foregroundStyle(.secondary)
					}
				}
			}
		}
	}
}

struct UsageBarRow: View {
	let item: UsageItem
	let detail: String?
	let maximum: Double
	let devices: [DeviceUsage]
	let selectedDeviceIDs: Set<String>?
	let previewDeviceID: String?

	private var deviceNames: [String: String] {
		Dictionary(uniqueKeysWithValues: devices.map { ($0.deviceID, $0.deviceName) })
	}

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
		if let previewDeviceID {
			return item.deviceSeconds[previewDeviceID] ?? 0
		}
		return item.seconds
	}

	private var displayedDeviceLabel: String? {
		if let selectedDeviceIDs {
			let names = selectedDeviceIDs.compactMap { deviceNames[$0] }.sorted()
			return names.isEmpty ? nil : names.joined(separator: " + ")
		}
		if let previewDeviceID {
			return deviceNames[previewDeviceID] ?? previewDeviceID
		}
		return nil
	}

	private var barSeconds: Double {
		selectedDeviceIDs == nil ? item.seconds : displayedSeconds
	}

	private func segmentOpacity(for deviceID: String) -> Double {
		if selectedDeviceIDs != nil { return 1 }
		guard let previewDeviceID else { return 1 }
		return deviceID == previewDeviceID ? 1 : 0.18
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(alignment: .firstTextBaseline) {
				Text(item.name).lineLimit(1)
				if let detail, detail != item.name {
					Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
				}
				Spacer()
				Text(TimeSupport.formatDuration(displayedSeconds))
					.monospacedDigit()
					.fontWeight(.medium)
					.help(displayedDeviceLabel.map { "\($0): \(TimeSupport.formatDuration(displayedSeconds))" } ?? "\(item.name): \(TimeSupport.formatDuration(item.seconds))")
			}
			GeometryReader { geometry in
				let barWidth = max(4, geometry.size.width * CGFloat(maximum > 0 ? barSeconds / maximum : 0))
				ZStack(alignment: .leading) {
					RoundedRectangle(cornerRadius: 3).fill(.quaternary)
					if segments.isEmpty {
						RoundedRectangle(cornerRadius: 3)
							.fill(ScreenTimePalette.danger)
							.frame(width: barWidth)
							.opacity(selectedDeviceIDs == nil && previewDeviceID == nil ? 1 : 0.18)
					} else {
						HStack(spacing: 0) {
							ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
								let fraction = barSeconds > 0 ? segment.seconds / barSeconds : 0
								Rectangle()
									.fill(DeviceColor.color(for: segment.deviceID))
									.frame(width: max(1, barWidth * CGFloat(fraction)))
									.opacity(segmentOpacity(for: segment.deviceID))
							}
						}
						.frame(width: barWidth, alignment: .leading)
						.clipShape(RoundedRectangle(cornerRadius: 3))
					}
				}
			}
			.frame(height: 8)
		}
	}
}

private struct PermissionFolderRow: View {
	let folder: PermissionFolder
	let onCopy: (String) -> Void
	@State private var copied = false

	var body: some View {
		Button {
			onCopy(folder.path)
			copied = true
			Task { @MainActor in
				try? await Task.sleep(for: .seconds(1.5))
				copied = false
			}
		} label: {
			HStack(alignment: .firstTextBaseline, spacing: 8) {
				Image(systemName: folder.readable ? "checkmark.circle.fill" : (folder.required ? "xmark.circle.fill" : "circle.dashed"))
					.foregroundStyle(folder.readable ? .green : (folder.required ? .orange : .secondary))
				VStack(alignment: .leading, spacing: 2) {
					Text(folder.title + (folder.required ? "" : " — optional"))
						.font(.callout.weight(.medium))
					Text(folder.path)
						.font(.system(.caption, design: .monospaced))
						.foregroundStyle(.secondary)
					Text(folder.purpose)
						.font(.caption)
						.foregroundStyle(.secondary)
				}
				Spacer(minLength: 8)
				VStack(alignment: .trailing, spacing: 4) {
					Image(systemName: copied ? "checkmark" : "doc.on.doc")
					Text(copied ? "Copied" : "Copy path")
				}
				.font(.caption)
				.foregroundStyle(copied ? .green : .secondary)
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.help("Click to copy " + folder.path)
	}
}

private struct EditableDeviceName: NSViewRepresentable {
	let text: String
	let onCommit: (String) -> Void

	func makeCoordinator() -> Coordinator {
		Coordinator(self)
	}

	func makeNSView(context: Context) -> EditableNameField {
		let field = EditableNameField(frame: .zero)
		field.isEditable = true
		field.isSelectable = true
		field.isBordered = false
		field.isBezeled = false
		field.drawsBackground = false
		field.focusRingType = .none
		field.font = .systemFont(ofSize: NSFont.systemFontSize)
		field.textColor = .labelColor
		field.lineBreakMode = .byTruncatingTail
		field.maximumNumberOfLines = 1
		field.cell?.usesSingleLineMode = true
		field.cell?.isScrollable = true
		field.delegate = context.coordinator
		field.stringValue = text
		field.placeholderString = text
		field.setContentHuggingPriority(.required, for: .horizontal)
		field.setContentCompressionResistancePriority(.required, for: .horizontal)
		field.setAccessibilityLabel("Device name")
		context.coordinator.startMonitoring(field: field)
		return field
	}

	func updateNSView(_ nsView: EditableNameField, context: Context) {
		context.coordinator.parent = self
		context.coordinator.startMonitoring(field: nsView)
		nsView.placeholderString = text
		if nsView.currentEditor() == nil && nsView.stringValue != text {
			nsView.stringValue = text
		}
	}

	static func dismantleNSView(_ nsView: EditableNameField, coordinator: Coordinator) {
		coordinator.stopMonitoring()
	}

	func sizeThatFits(_ proposal: ProposedViewSize, nsView: EditableNameField, context: Context) -> CGSize? {
		let font = nsView.font ?? .systemFont(ofSize: NSFont.systemFontSize)
		let sample = nsView.stringValue.isEmpty ? text : nsView.stringValue
		let measured = (sample as NSString).size(withAttributes: [.font: font])
		let width = max(24, ceil(measured.width) + 4)
		let height = ceil((font.ascender - font.descender + font.leading)) + 2
		return CGSize(width: width, height: max(18, height))
	}

	final class Coordinator: NSObject, NSTextFieldDelegate {
		var parent: EditableDeviceName
		private var eventMonitor: Any?
		private var keyObserver: NSObjectProtocol?
		private weak var observedWindow: NSWindow?

		init(_ parent: EditableDeviceName) {
			self.parent = parent
		}

		deinit {
			stopMonitoring()
		}

		func startMonitoring(field: EditableNameField) {
			if eventMonitor == nil {
				eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak field] event in
					guard let field, field.currentEditor() != nil, let window = field.window, event.window === window else { return event }
					let point = field.convert(event.locationInWindow, from: nil)
					if !field.bounds.contains(point) {
						window.makeFirstResponder(nil)
					}
					return event
				}
			}
			if let window = field.window, observedWindow !== window {
				if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
				observedWindow = window
				keyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak field] _ in
					Task { @MainActor in
						field?.window?.makeFirstResponder(nil)
					}
				}
			}
		}

		func stopMonitoring() {
			if let eventMonitor {
				NSEvent.removeMonitor(eventMonitor)
				self.eventMonitor = nil
			}
			if let keyObserver {
				NotificationCenter.default.removeObserver(keyObserver)
				self.keyObserver = nil
			}
		}

		func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
			if commandSelector == #selector(NSResponder.insertNewline(_:)) {
				if let field = control as? NSTextField {
					let value = field.stringValue
					if value != parent.text {
						parent.onCommit(value)
					}
				}
				control.window?.makeFirstResponder(nil)
				return true
			}
			if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
				(control as? NSTextField)?.stringValue = parent.text
				control.window?.makeFirstResponder(nil)
				return true
			}
			return false
		}

		func controlTextDidEndEditing(_ obj: Notification) {
			guard let field = obj.object as? NSTextField else { return }
			field.stringValue = parent.text
		}
	}
}

private final class EditableNameField: NSTextField {
	private var allowFocus = false

	override func mouseDown(with event: NSEvent) {
		allowFocus = true
		super.mouseDown(with: event)
		selectText(nil)
	}

	override func becomeFirstResponder() -> Bool {
		guard allowFocus else { return false }
		return super.becomeFirstResponder()
	}

	override func resignFirstResponder() -> Bool {
		let result = super.resignFirstResponder()
		if result { allowFocus = false }
		return result
	}
}

private struct OverlayScrollerConfigurator: NSViewRepresentable {
	final class ProbeView: NSView {
		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			configure()
		}

		override func layout() {
			super.layout()
			configure()
		}

		func configure() {
			var candidate = superview
			while let view = candidate {
				if let scrollView = view as? NSScrollView {
					if scrollView.scrollerStyle != .overlay {
						scrollView.scrollerStyle = .overlay
					}
					return
				}
				candidate = view.superview
			}
		}
	}

	func makeNSView(context: Context) -> ProbeView {
		ProbeView()
	}

	func updateNSView(_ nsView: ProbeView, context: Context) {
		nsView.configure()
	}
}
