import Foundation
import SwiftUI
import AppKit
import LibreScreenTimeCore

enum MacAppTab: String, CaseIterable, Identifiable {
	case usage
	case macSync
	case settings

	var id: String { rawValue }

	var title: String {
		switch self {
		case .usage: return "Usage"
		case .macSync: return "Mac Sync"
		case .settings: return "Settings"
		}
	}

	var systemImage: String {
		switch self {
		case .usage: return "hourglass"
		case .macSync: return "laptopcomputer.and.iphone"
		case .settings: return "gearshape"
		}
	}
}

@MainActor
final class AppModel: ObservableObject {
	@Published var report: UsageReport?
	@Published var todayReport: UsageReport?
	@Published var weekReport: UsageWeekReport?
	@Published var calendarTimeline: UsageCalendarTimeline?
	@Published var monthReport: UsageMonthReport?
	@Published var calendarMonthStart: Date = UsageCalendar.monthStart(for: Date())
	@Published var selection: UsageCalendarSelection = .day(Calendar.current.startOfDay(for: Date()))
	@Published var earliestDay: Date = Calendar.current.startOfDay(for: Date())
	@Published var earliestMonthStart: Date = UsageCalendar.monthStart(for: Date())
	@Published var latestMonthStart: Date = UsageCalendar.monthStart(for: Date())
	@Published var retentionPolicy: RetentionPolicy = .unlimited
	@Published var selectedTab: MacAppTab = .usage
	@Published var devices: [DeviceInfo] = []
	@Published var hiddenDevices: [DeviceInfo] = []
	@Published var deviceColors: [String: String] = [:]
	@Published var sources: [SourceStatus] = []
	@Published var folders: [PermissionFolder] = MacPermissions.folders()
	@Published var errorMessage: String?
	@Published var isLoading = false
	@Published var lastUpdated: Date?
	@Published var serverRunning = false
	@Published var serverError: String?
	@Published var serverEnabled: Bool {
		didSet { UserDefaults.standard.set(serverEnabled, forKey: "serverEnabled") }
	}
	@Published var serverPort: String {
		didSet { UserDefaults.standard.set(serverPort, forKey: "serverPort") }
	}
	@Published var serverToken: String {
		didSet { UserDefaults.standard.set(serverToken, forKey: "serverToken") }
	}
	@Published var syncEnabled: Bool {
		didSet { UserDefaults.standard.set(syncEnabled, forKey: "syncEnabled") }
	}
	@Published var syncRunning = false
	@Published var syncError: String?
	@Published var pairingCode: PairingCodeInfo?
	@Published var pairedPhones: [PairedPhone] = []

	let syncPort = SyncCrypto.syncPort
	let syncServiceName: String

	private let service: MacUsageService
	private let retentionStore: RetentionStore
	private let hiddenStore: HiddenDeviceStore
	private let colorStore: DeviceColorStore
	private let migrateLegacyColors: Bool
	private let syncService: MacSyncService
	private var server: HTTPServer?
	private var syncServer: HTTPServer?
	private var didBootstrap = false
	private var monthReports: [Date: UsageMonthReport] = [:]
	private var selectionLoadGeneration = 0
	private var syncTimer: Timer?
	private var permissionTimer: Timer?

	init() {
		let savedPort = UserDefaults.standard.string(forKey: "serverPort") ?? String(LibreScreenTimeVersion.defaultHTTPPort)
		let savedToken = UserDefaults.standard.string(forKey: "serverToken") ?? ""
		let savedServerEnabled = (UserDefaults.standard.object(forKey: "serverEnabled") as? Bool) ?? true
		let savedSyncEnabled = (UserDefaults.standard.object(forKey: "syncEnabled") as? Bool) ?? true
		let hostName = Host.current().localizedName ?? "Mac"
		let retentionStore = RetentionStore()
		let hiddenStore = HiddenDeviceStore()
		let colorStore = DeviceColorStore()
		let priorDataURLs = [
			LibreScreenTimePaths.defaultSnapshotURL(),
			LibreScreenTimePaths.defaultConfigURL(),
			LibreScreenTimePaths.defaultRetentionURL(),
			LibreScreenTimePaths.defaultDeviceAliasesURL(),
			LibreScreenTimePaths.defaultHiddenDevicesURL(),
			LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("sync-state.json"),
		]
		let migrateLegacyColors = priorDataURLs.contains { FileManager.default.fileExists(atPath: $0.path) }
		let service = MacUsageService(retention: retentionStore, hiddenDevices: hiddenStore, deviceColors: colorStore)
		let usageService = MacUsageService(retention: retentionStore, hiddenDevices: hiddenStore, deviceColors: colorStore)
		self.serverPort = savedPort
		self.serverToken = savedToken
		self.serverEnabled = savedServerEnabled
		self.syncEnabled = savedSyncEnabled
		self.syncServiceName = "Libre Screen Time - \(hostName)"
		self.retentionStore = retentionStore
		self.hiddenStore = hiddenStore
		self.colorStore = colorStore
		self.migrateLegacyColors = migrateLegacyColors
		self.service = service
		self.retentionPolicy = retentionStore.policy()
		self.syncService = MacSyncService(
			stateURL: LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("sync-state.json"),
			retentionStore: retentionStore,
			snapshotProvider: { retention, macPublicKey in
				let current = Date()
				let calendar = Calendar.current
				let start = retention.cutoff(now: current, calendar: calendar) ?? Date(timeIntervalSince1970: 0)
				let collection = try usageService.collect(in: DateInterval(start: start, end: current))
				let macDeviceID = "mac-" + String(macPublicKey.filter { $0.isLetter || $0.isNumber }.prefix(8))
				let localName = collection.devices.first(where: { $0.id == DeviceInfo.localID })?.name ?? Host.current().localizedName ?? "Mac"
				var samples = collection.samples
				for index in samples.indices where samples[index].deviceID == DeviceInfo.localID {
					samples[index].deviceID = macDeviceID
					samples[index].deviceName = localName
					samples[index].deviceModel = "Mac"
				}
				var devices = collection.devices.map { device -> DeviceInfo in
					if device.id == DeviceInfo.localID {
						return DeviceInfo(id: macDeviceID, name: localName, model: "Mac", platform: "macOS", isLocal: false)
					}
					return device
				}
				if !devices.contains(where: { $0.id == macDeviceID }) {
					devices.insert(DeviceInfo(id: macDeviceID, name: localName, model: "Mac", platform: "macOS", isLocal: false), at: 0)
				}
				var aliases = usageService.deviceAliases.aliases()
				if let localAlias = aliases.removeValue(forKey: DeviceInfo.localID) {
					aliases[macDeviceID] = localAlias
				}
				let colorIDs = collection.devices.map(\.id) + [DeviceInfo.localID]
				_ = usageService.deviceColors.prepare(deviceIDs: colorIDs, seedLegacy: migrateLegacyColors)
				var colors = usageService.deviceColors.colors()
				if let localColor = colors.removeValue(forKey: DeviceInfo.localID) {
					colors[macDeviceID] = localColor
				}
				let deviceIDs = Set(devices.map(\.id))
				colors = colors.filter { deviceIDs.contains($0.key) }
				let snapshot = UsageSnapshotFile(generatedAt: current, samples: samples, devices: devices, sources: collection.sources, notes: collection.notes)
				return SyncSnapshotPayload(generatedAt: current, macDeviceID: macDeviceID, macName: localName, snapshot: snapshot, retention: retentionStore.setting(), deviceAliases: aliases.isEmpty ? nil : aliases, deviceColors: colors.isEmpty ? nil : colors)
			}
		)
		self.pairedPhones = syncService.phones()
		syncService.setPairingRequestHandler { [weak self] in
			Task { @MainActor in
				self?.handleRemotePairingRequest()
			}
		}
		syncService.setRetentionChangedHandler { [weak self] in
			Task { @MainActor in
				await self?.handleRemoteRetentionChange()
			}
		}
	}

	isolated deinit {
		syncTimer?.invalidate()
		permissionTimer?.invalidate()
	}

	var menuBarTitle: String {
		guard let todayReport = todayReport ?? report else { return "Screen Time" }
		return TimeSupport.formatDuration(todayReport.totalSeconds) + (todayReport.totalIsEstimate ? "~" : "")
	}

	var currentMonthStart: Date {
		UsageCalendar.monthStart(for: Date())
	}

	var missingRequiredFolders: [PermissionFolder] {
		folders.filter { $0.required && !$0.readable }
	}

	var needsPermissionSetup: Bool {
		!missingRequiredFolders.isEmpty
	}

	var requiredFolderPaths: [String] {
		folders.filter(\.required).map(\.path)
	}

	var serverURL: String {
		"http://127.0.0.1:\(serverPort)"
	}

	var mcpConfig: String {
		let binary = Bundle.main.bundlePath + "/Contents/Helpers/libre-screen-time"
		return """
		{
		  "mcpServers": {
		    "libre-screen-time": {
		      "command": "\(binary)",
		      "args": ["mcp"]
		    }
		  }
		}
		"""
	}

	func bootstrap() async {
		guard !didBootstrap else { return }
		didBootstrap = true
		folders = MacPermissions.folders()
		await refresh()
		if serverEnabled && !serverRunning {
			startServer()
		}
		if syncEnabled && !syncRunning {
			startSyncServer()
		}
		startPermissionPolling()
	}

	private func validatedSelection(_ candidate: UsageCalendarSelection, monthStart: Date, earliestDay: Date, now: Date, calendar: Calendar) -> UsageCalendarSelection {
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

	private func clampedMonth(_ date: Date, calendar: Calendar = .current) -> Date {
		let month = UsageCalendar.monthStart(for: date, calendar: calendar)
		return min(max(month, earliestMonthStart), latestMonthStart)
	}

	private func loadMonthReport(month: Date, now: Date) async throws -> UsageMonthReport {
		if let cached = monthReports[month] { return cached }
		let calendar = Calendar.current
		let monthEnd = UsageCalendar.monthEnd(startingAt: month, calendar: calendar)
		let queryEnd = max(month, min(monthEnd, now))
		let loaded = try await service.monthReport(for: UsageQuery(start: month, end: queryEnd), monthStart: month)
		monthReports[month] = loaded
		return loaded
	}

	private func loadReport(for selection: UsageCalendarSelection, now: Date, calendar: Calendar) async throws -> (report: UsageReport, week: UsageWeekReport?) {
		switch selection {
		case .month:
			let month = try await loadMonthReport(month: calendarMonthStart, now: now)
			return (month.report, nil)
		case .day(let date):
			let dayStart = calendar.startOfDay(for: date)
			let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
			let end = min(nextDay, now)
			if end > dayStart {
				return (try await service.report(for: UsageQuery(start: dayStart, end: end)), nil)
			}
			let emptyQuery = UsageQuery(start: dayStart, end: dayStart)
			return (UsageAnalytics.report(samples: [], devices: [], query: emptyQuery, generatedAt: now), nil)
		case .week(let weekStart):
			let weekEnd = UsageWeekCalendar.weekEnd(startingAt: weekStart, calendar: calendar)
			let end = min(weekEnd, now)
			if end > weekStart {
				let week = try await service.weekReport(for: UsageQuery(start: weekStart, end: end), weekStart: weekStart)
				return (week.report, week)
			}
			let emptyQuery = UsageQuery(start: weekStart, end: weekStart)
			let emptyWeek = UsageAnalytics.weekReport(samples: [], devices: [], query: emptyQuery, weekStart: weekStart, generatedAt: now)
			return (emptyWeek.report, emptyWeek)
		case .weekday(let weekday):
			let start = calendar.startOfDay(for: earliestDay)
			if now > start {
				let loaded = try await service.weekdayReport(for: UsageQuery(start: start, end: now), weekday: weekday, earliestDay: start, latestDay: now)
				return (loaded, nil)
			}
			let emptyQuery = UsageQuery(start: start, end: start)
			return (UsageAnalytics.report(samples: [], devices: [], query: emptyQuery, generatedAt: now), nil)
		case .weeks, .months:
			let start = calendar.startOfDay(for: earliestDay)
			if now > start {
				return (try await service.report(for: UsageQuery(start: start, end: now)), nil)
			}
			let emptyQuery = UsageQuery(start: start, end: start)
			return (UsageAnalytics.report(samples: [], devices: [], query: emptyQuery, generatedAt: now), nil)
		}
	}

	func refresh() async {
		isLoading = true
		selectionLoadGeneration += 1
		defer { isLoading = false }
		folders = MacPermissions.folders()
		do {
			let now = Date()
			let calendar = Calendar.current
			let todayStart = calendar.startOfDay(for: now)
			let policy = retentionStore.policy()
			retentionPolicy = policy
			let todayQuery = UsageQuery.today(now: now)
			let today = try await service.report(for: todayQuery)
			todayReport = today

			let latestMonth = UsageCalendar.monthStart(for: now, calendar: calendar)
			let timeline = try await service.calendarTimeline(now: now)
			let earliest = min(calendar.startOfDay(for: timeline.firstUsageDay ?? now), todayStart)
			earliestDay = earliest
			earliestMonthStart = timeline.earliestMonthStart ?? UsageCalendar.monthStart(for: earliest, calendar: calendar)
			latestMonthStart = timeline.latestMonthStart ?? latestMonth
			calendarTimeline = timeline
			monthReports.removeAll()

			let month = clampedMonth(calendarMonthStart, calendar: calendar)
			calendarMonthStart = month
			selection = validatedSelection(selection, monthStart: month, earliestDay: earliest, now: now, calendar: calendar)

			switch selection {
			case .month:
				let loadedMonth = try await loadMonthReport(month: month, now: now)
				monthReport = loadedMonth
				report = loadedMonth.report
				weekReport = nil
			case .day(let date):
				monthReport = nil
				if calendar.isDate(date, inSameDayAs: now) {
					report = today
					weekReport = nil
				} else {
					let loaded = try await loadReport(for: selection, now: now, calendar: calendar)
					report = loaded.report
					weekReport = loaded.week
				}
			case .week:
				monthReport = nil
				let loaded = try await loadReport(for: selection, now: now, calendar: calendar)
				report = loaded.report
				weekReport = loaded.week
		
			case .weekday, .weeks, .months:
				monthReport = nil
				let loaded = try await loadReport(for: selection, now: now, calendar: calendar)
				report = loaded.report
				weekReport = nil
			}
			let allDevices = try await service.allDevices()
			deviceColors = colorStore.prepare(deviceIDs: allDevices.map(\.id), seedLegacy: migrateLegacyColors)
			let hiddenIDs = hiddenStore.hiddenDeviceIDs()
			hiddenDevices = allDevices.filter { hiddenIDs.contains($0.id) }
			devices = allDevices.filter { !hiddenIDs.contains($0.id) }
			sources = await service.status()
			errorMessage = nil
			lastUpdated = now
			if let snapshot = try? service.makeSnapshot(in: DateInterval(start: todayQuery.start, end: todayQuery.end)) {
				try? SnapshotStore.write(snapshot, to: LibreScreenTimePaths.defaultSnapshotURL())
			}
		} catch {
			calendarTimeline = nil
			report = nil
			weekReport = nil
			monthReport = nil
			monthReports.removeAll()
			errorMessage = error.localizedDescription
			sources = await service.status()
		}
		folders = MacPermissions.folders()
		pairedPhones = syncService.phones()
		refreshPairingState()
		if needsPermissionSetup {
			startPermissionPolling()
		}
	}

	private func updateSelectedReport() async {
		selectionLoadGeneration += 1
		let generation = selectionLoadGeneration
		let now = Date()
		let calendar = Calendar.current
		let currentSelection = selection
		let currentMonth = calendarMonthStart
		do {
			if case .month = currentSelection {
				let loaded = try await loadMonthReport(month: currentMonth, now: now)
				guard generation == selectionLoadGeneration, selection == currentSelection, calendarMonthStart == currentMonth else { return }
				monthReport = loaded
				report = loaded.report
				weekReport = nil
				errorMessage = nil
				return
			}
			if case .day(let date) = currentSelection, calendar.isDate(date, inSameDayAs: now), let todayReport {
				guard generation == selectionLoadGeneration else { return }
				report = todayReport
				weekReport = nil
				errorMessage = nil
				return
			}
			let loaded = try await loadReport(for: currentSelection, now: now, calendar: calendar)
			guard generation == selectionLoadGeneration, selection == currentSelection, calendarMonthStart == currentMonth else { return }
			report = loaded.report
			weekReport = loaded.week
			errorMessage = nil
		} catch {
			if generation == selectionLoadGeneration {
				errorMessage = error.localizedDescription
			}
		}
	}

	func selectDay(_ date: Date) async {
		let calendar = Calendar.current
		let now = Date()
		let day = calendar.startOfDay(for: date)
		let todayStart = calendar.startOfDay(for: now)
		guard day <= todayStart, day >= earliestDay else { return }
		if let timeline = calendarTimeline, timeline.month(containing: day, calendar: calendar) == nil { return }
		let targetMonth = clampedMonth(day, calendar: calendar)
		if case .day(let selected) = selection, calendar.isDate(selected, inSameDayAs: day) {
			calendarMonthStart = targetMonth
			selection = .month
			await updateSelectedReport()
			return
		}
		calendarMonthStart = targetMonth
		selection = .day(day)
		await updateSelectedReport()
	}

	func selectWeek(_ weekStart: Date, visibleMonth: Date) async {
		let calendar = Calendar.current
		let now = Date()
		let ws = UsageWeekCalendar.weekStart(for: weekStart, calendar: calendar)
		let weekEnd = UsageWeekCalendar.weekEnd(startingAt: ws, calendar: calendar)
		guard ws <= UsageWeekCalendar.weekStart(for: now, calendar: calendar), weekEnd > earliestDay else { return }
		let hintedMonth = clampedMonth(visibleMonth, calendar: calendar)
		let targetMonth: Date
		if let timeline = calendarTimeline, let week = timeline.weeks.first(where: { calendar.isDate($0.weekStart, inSameDayAs: ws) }), timeline.month(containing: hintedMonth, calendar: calendar) != nil {
			let hintedEnd = UsageCalendar.monthEnd(startingAt: hintedMonth, calendar: calendar)
			if ws < hintedEnd, weekEnd > hintedMonth {
				targetMonth = hintedMonth
			} else {
				targetMonth = clampedMonth(UsageCalendar.ownerMonthStart(for: week, calendar: calendar), calendar: calendar)
			}
		} else {
			let monthEnd = UsageCalendar.monthEnd(startingAt: hintedMonth, calendar: calendar)
			guard ws < monthEnd, weekEnd > hintedMonth else { return }
			targetMonth = hintedMonth
		}
		if case .week(let selected) = selection, calendar.isDate(selected, inSameDayAs: ws) {
			calendarMonthStart = targetMonth
			selection = .month
			await updateSelectedReport()
			return
		}
		calendarMonthStart = targetMonth
		selection = .week(ws)
		await updateSelectedReport()
	}

	func selectMonth(_ month: Date) async {
		guard calendarTimeline != nil else {
			await refresh()
			return
		}
		let target = clampedMonth(month)
		if case .month = selection, target == calendarMonthStart {
			await goToToday()
			return
		}
		calendarMonthStart = target
		selection = .month
		await updateSelectedReport()
	}

	func selectVisibleMonth(_ visibleMonth: Date) async {
		guard case .month = selection else { return }
		let target = clampedMonth(visibleMonth)
		guard target != calendarMonthStart || monthReport == nil else { return }
		calendarMonthStart = target
		selection = .month
		await updateSelectedReport()
	}

	func selectWeeks() async {
		if case .weeks = selection {
			await goToToday()
			return
		}
		selection = .weeks
		await updateSelectedReport()
	}

	func selectMonths() async {
		if case .months = selection {
			await goToToday()
			return
		}
		selection = .months
		await updateSelectedReport()
	}

	func selectWeekday(_ weekday: Int) async {
		let calendar = Calendar.current
		let now = Date()
		let start = calendar.startOfDay(for: earliestDay)
		let todayStart = calendar.startOfDay(for: now)
		guard !UsageCalendar.weekdayDates(forWeekday: weekday, from: start, through: todayStart, calendar: calendar).isEmpty else { return }
		if case .weekday(let current) = selection, current == weekday {
			if let month = UsageCalendar.majorityMonth(forWeekday: weekday, from: start, through: todayStart, calendar: calendar) {
				await selectMonth(month)
			}
			return
		}
		selection = .weekday(weekday)
		await updateSelectedReport()
	}

	func goToToday() async {
		if calendarTimeline == nil {
			await refresh()
			return
		}
		let calendar = Calendar.current
		let now = Date()
		calendarMonthStart = clampedMonth(UsageCalendar.monthStart(for: now, calendar: calendar), calendar: calendar)
		selection = .day(calendar.startOfDay(for: now))
		await updateSelectedReport()
	}

	func setRetention(_ policy: RetentionPolicy) async {
		do {
			let setting = try retentionStore.setPolicy(policy)
			retentionPolicy = setting.policy
		} catch {
			self.errorMessage = "Could not save retention: \(error.localizedDescription)"
			return
		}
		await refresh()
	}

	func hideDevice(id: String) async {
		do {
			try hiddenStore.hide(id)
		} catch {
			self.errorMessage = "Could not hide device: \(error.localizedDescription)"
			return
		}
		await refresh()
	}

	func unhideDevice(id: String) async {
		do {
			try hiddenStore.unhide(id)
		} catch {
			self.errorMessage = "Could not unhide device: \(error.localizedDescription)"
			return
		}
		await refresh()
	}

	private func handleRemoteRetentionChange() async {
		let latest = retentionStore.policy()
		if latest != retentionPolicy {
			retentionPolicy = latest
		}
		await refresh()
	}

	private func startPermissionPolling() {
		guard permissionTimer == nil else { return }
		permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
			Task { @MainActor in
				self?.pollPermissions()
			}
		}
	}

	private func pollPermissions() {
		guard !isLoading else { return }
		let latest = MacPermissions.folders()
		folders = latest
		guard !latest.contains(where: { $0.required && !$0.readable }) else { return }
		permissionTimer?.invalidate()
		permissionTimer = nil
		if needsPermissionSetup || report == nil || errorMessage != nil {
			Task { await refresh() }
		}
	}

	func setServerEnabled(_ enabled: Bool) {
		serverEnabled = enabled
		if enabled {
			startServer()
		} else {
			stopServer()
		}
	}

	func startServer() {
		stopServer()
		serverError = nil
		guard let port = UInt16(serverPort), port > 0 else {
			serverError = "Enter a port between 1 and 65535."
			serverRunning = false
			return
		}
		let token = serverToken.trimmingCharacters(in: .whitespacesAndNewlines)
		let router = HTTPRouter(provider: service, token: token.isEmpty ? nil : token)
		let server = HTTPServer(router: router, host: "127.0.0.1", port: port)
		do {
			try server.start()
			self.server = server
			serverRunning = true
		} catch {
			serverError = error.localizedDescription
			serverRunning = false
		}
	}

	func stopServer() {
		server?.stop()
		server = nil
		serverRunning = false
	}

	func setSyncEnabled(_ enabled: Bool) {
		syncEnabled = enabled
		if enabled {
			startSyncServer()
		} else {
			stopSyncServer()
		}
	}

	func startSyncServer() {
		stopSyncServer()
		syncError = nil
		let syncService = self.syncService
		let server = HTTPServer(
			handler: { request in await syncService.respond(to: request) },
			host: "0.0.0.0",
			port: syncPort,
			bonjourServiceName: syncServiceName
		)
		do {
			try server.start()
			self.syncServer = server
			syncRunning = true
			pairedPhones = syncService.phones()
		} catch {
			syncError = error.localizedDescription
			syncRunning = false
		}
	}

	func stopSyncServer() {
		syncServer?.stop()
		syncServer = nil
		syncRunning = false
		pairingCode = nil
		syncService.cancelPairing()
		if let syncTimer {
			syncTimer.invalidate()
			self.syncTimer = nil
		}
	}

	func showPairingCode() {
		pairingCode = syncService.startPairing()
		pairedPhones = syncService.phones()
		startSyncTimer()
	}

	private func handleRemotePairingRequest() {
		guard syncRunning else { return }
		if let active = syncService.activePairingCode() {
			pairingCode = active
		} else {
			pairingCode = syncService.startPairing()
		}
		pairedPhones = syncService.phones()
		startSyncTimer()
		PairingWindowController.shared.show(model: self)
	}

	private func startSyncTimer() {
		syncTimer?.invalidate()
		syncTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
			Task { @MainActor in
				self?.refreshPairingState()
			}
		}
	}

	func cancelPairingCode() {
		syncService.cancelPairing()
		pairingCode = nil
		syncTimer?.invalidate()
		syncTimer = nil
	}

	func refreshPairingState() {
		pairedPhones = syncService.phones()
		if let active = syncService.activePairingCode() {
			pairingCode = active
		} else if pairingCode != nil {
			pairingCode = nil
			syncTimer?.invalidate()
			syncTimer = nil
		}
	}

	func removePhone(_ phone: PairedPhone) {
		syncService.removePhone(iphonePublicKey: phone.iphonePublicKey)
		pairedPhones = syncService.phones()
	}

	func renameDevice(id: String, to name: String) async {
		do {
			try service.setDeviceAlias(name, for: id)
		} catch {
			self.errorMessage = "Could not save the device name: \(error.localizedDescription)"
			return
		}
		await refresh()
	}

	func setDeviceColor(id: String, hex: String) {
		do {
			deviceColors = try colorStore.setColor(hex, for: id)
		} catch {
			self.errorMessage = "Could not save the device color: \(error.localizedDescription)"
		}
	}

	func openFilesAndFoldersSettings() {
		// Probe the folders first so access state is fresh before opening Files & Folders.
		folders = MacPermissions.folders()
		if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders") {
			NSWorkspace.shared.open(url)
		}
	}

	func openShortcuts() {
		if let url = URL(string: "shortcuts://") {
			NSWorkspace.shared.open(url)
		}
	}

	func copyToPasteboard(_ text: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
	}
}
