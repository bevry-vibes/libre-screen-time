import Foundation

public final class SyncedMacStore: @unchecked Sendable {
	private struct Persisted: Codable {
		var identity: SyncKeyPair
		var pairedMacs: [PairedMac]
		var snapshots: [SyncedMacSnapshot]
	}

	public let url: URL
	private let lock = NSLock()
	private var state: Persisted

	public init(url: URL = SyncedMacStore.defaultURL()) {
		self.url = url
		if let data = try? Data(contentsOf: url), let loaded = try? JSONCoding.decoder().decode(Persisted.self, from: data) {
			self.state = loaded
		} else {
			self.state = Persisted(identity: SyncKeyPair.generate(), pairedMacs: [], snapshots: [])
			writeLocked()
		}
	}

	public static func defaultURL() -> URL {
		LibreScreenTimePaths.applicationSupportDirectory().appendingPathComponent("mac-sync.json")
	}

	public static let shared = SyncedMacStore()

	private func writeLocked() {
		let directory = url.deletingLastPathComponent()
		try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		guard let data = try? JSONCoding.encode(state) else { return }
		var options: Data.WritingOptions = [.atomic]
#if os(iOS)
		options.insert(.completeFileProtectionUntilFirstUserAuthentication)
#endif
		try? data.write(to: url, options: options)
#if os(macOS)
		try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
#endif
	}

	public func identity() -> SyncKeyPair {
		lock.lock()
		defer { lock.unlock() }
		return state.identity
	}

	public func phoneIdentity() -> SyncKeyPair {
		identity()
	}

	public func pairedMacs() -> [PairedMac] {
		lock.lock()
		defer { lock.unlock() }
		return state.pairedMacs
	}

	public func snapshots() -> [SyncedMacSnapshot] {
		lock.lock()
		defer { lock.unlock() }
		return state.snapshots.sorted { $0.syncedAt > $1.syncedAt }
	}

	public func upsertPaired(_ mac: PairedMac) {
		lock.lock()
		state.pairedMacs.removeAll { $0.macPublicKey == mac.macPublicKey }
		state.pairedMacs.append(mac)
		writeLocked()
		lock.unlock()
	}

	public func markSynced(macPublicKey: String, at date: Date) {
		lock.lock()
		if let index = state.pairedMacs.firstIndex(where: { $0.macPublicKey == macPublicKey }) {
			state.pairedMacs[index].lastSyncedAt = date
			writeLocked()
		}
		lock.unlock()
	}

	public func removePaired(macPublicKey: String) {
		lock.lock()
		state.pairedMacs.removeAll { $0.macPublicKey == macPublicKey }
		state.snapshots.removeAll { $0.macPublicKey == macPublicKey }
		writeLocked()
		lock.unlock()
	}

	public func upsertSnapshot(_ snapshot: SyncedMacSnapshot) {
		lock.lock()
		state.snapshots.removeAll { $0.macPublicKey == snapshot.macPublicKey }
		state.snapshots.append(snapshot)
		if let index = state.pairedMacs.firstIndex(where: { $0.macPublicKey == snapshot.macPublicKey }) {
			state.pairedMacs[index].lastSyncedAt = snapshot.syncedAt
			state.pairedMacs[index].name = snapshot.macName
		}
		writeLocked()
		lock.unlock()
	}

	public struct Combined {
		public var samples: [UsageSample]
		public var devices: [DeviceInfo]
		public var sources: [SourceStatus]
		public var notes: [String]
		public var generatedAt: Date
	}

	public func combinedSnapshot(policy: RetentionPolicy = .unlimited, now: Date = Date(), calendar: Calendar = .current) -> Combined? {
		lock.lock()
		let snapshots = state.snapshots
		lock.unlock()
		guard !snapshots.isEmpty else { return nil }
		let cutoff = policy.cutoff(now: now, calendar: calendar)
		var samples: [UsageSample] = []
		var devices: [DeviceInfo] = []
		var sources: [SourceStatus] = []
		var notes: [String] = []
		var generatedAt = Date.distantPast
		for snapshot in snapshots {
			let retained = snapshot.payload.snapshot.samples.compactMap { sample -> UsageSample? in
				guard let cutoff else { return sample }
				var copy = sample
				copy.start = max(sample.start, cutoff)
				guard copy.end > copy.start else { return nil }
				return copy
			}
			samples.append(contentsOf: retained)
			for device in snapshot.payload.snapshot.devices where !devices.contains(where: { $0.id == device.id }) {
				devices.append(device)
			}
			for source in snapshot.payload.snapshot.sources {
				sources.append(SourceStatus(id: "\(snapshot.macName):\(source.id)", path: source.path, available: source.available, readable: source.readable, recordCount: source.recordCount, note: source.note))
			}
			notes.append("Data synced from \(snapshot.macName) at \(TimeSupport.iso8601(snapshot.syncedAt)).")
			if snapshot.syncedAt > generatedAt { generatedAt = snapshot.syncedAt }
		}
		return Combined(samples: samples, devices: devices, sources: sources, notes: notes, generatedAt: generatedAt)
	}

	@discardableResult
	public func pruneSnapshots(policy: RetentionPolicy, now: Date = Date(), calendar: Calendar = .current) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		guard let cutoff = policy.cutoff(now: now, calendar: calendar) else { return false }
		var changed = false
		for index in state.snapshots.indices {
			let samples = state.snapshots[index].payload.snapshot.samples
			let retained = samples.compactMap { sample -> UsageSample? in
				var copy = sample
				copy.start = max(sample.start, cutoff)
				guard copy.end > copy.start else { return nil }
				return copy
			}
			if retained != samples {
				state.snapshots[index].payload.snapshot.samples = retained
				changed = true
			}
		}
		if changed { writeLocked() }
		return changed
	}
}
