import Foundation
import UIKit
import Network
import SwiftUI
import LibreScreenTimeCore

private enum MacSyncWorker {
	struct RefreshOutcome: Sendable {
		var result: SyncRefreshResult
		var setting: RetentionSetting
	}

	static func discover() async -> [DiscoveredMac] {
		await BonjourSyncBrowser().discover(timeout: 3)
	}

	static func refreshAll(store: SyncedMacStore, retentionStore: RetentionStore, setting: RetentionSetting) async -> RefreshOutcome {
		let macs = store.pairedMacs()
		guard !macs.isEmpty else {
			let message = "No Macs are paired. Open the Mac Sync tab and pair with your Mac."
			return RefreshOutcome(result: SyncRefreshResult(syncedMacs: 0, message: message, syncedAt: nil), setting: setting)
		}
		let found = await BonjourSyncBrowser().discover(timeout: 3)
		var currentSetting = setting
		var synced = 0
		var names: [String] = []
		var errors: [String] = []
		for mac in macs {
			do {
				let transport: any SyncTransport
				if let match = found.first(where: { $0.info.publicKey == mac.macPublicKey }) {
					transport = NWConnectionSyncTransport(endpoint: match.endpoint, timeout: 8)
				} else if let address = mac.manualAddress, let url = URL(string: "http://" + address) {
					transport = URLSessionSyncTransport(baseURL: url, timeout: 8)
				} else {
					errors.append("\(mac.name): not found on this network.")
					continue
				}
				let client = SyncHTTPClient(transport: transport)
				let payload = try await client.pull(macPublicKey: mac.macPublicKey, iphoneIdentity: store.identity(), days: 7, retention: currentSetting, now: Date())
				if let remote = payload.retention {
					let applied = retentionStore.applySynced(remote)
					if applied.setting != currentSetting {
						currentSetting = applied.setting
					}
				}
				let syncedAt = Date()
				let snapshot = SyncedMacSnapshot(macPublicKey: mac.macPublicKey, macName: payload.macName, syncedAt: syncedAt, payload: payload)
				store.upsertSnapshot(snapshot)
				store.pruneSnapshots(policy: currentSetting.policy)
				synced += 1
				names.append(mac.name)
			} catch {
				errors.append("\(mac.name): \(error.localizedDescription)")
			}
		}
		let message: String
		if synced > 0 && errors.isEmpty {
			message = "Synced \(synced) Mac\(synced == 1 ? "" : "s"): \(names.joined(separator: ", "))."
		} else if synced > 0 {
			message = "Synced \(synced) Mac\(synced == 1 ? "" : "s"). " + errors.joined(separator: " ")
		} else {
			message = errors.isEmpty ? "No Macs were synced." : errors.joined(separator: " ")
		}
		return RefreshOutcome(
			result: SyncRefreshResult(syncedMacs: synced, message: message, syncedAt: synced > 0 ? Date() : nil, errors: errors.isEmpty ? nil : errors),
			setting: currentSetting
		)
	}

	struct PairOutcome: Sendable {
		var paired: PairedMac?
		var firstSyncError: String?
		var pairError: String?
		var setting: RetentionSetting
	}

	static func pairAndPull(store: SyncedMacStore, retentionStore: RetentionStore, setting: RetentionSetting, transport: any SyncTransport, code: String, iphoneName: String, macName: String, manualAddress: String?) async -> PairOutcome {
		do {
			let client = SyncHTTPClient(transport: transport)
			let paired = try await client.pair(code: code, iphoneIdentity: store.identity(), iphoneName: iphoneName, macName: macName, manualAddress: manualAddress)
			store.upsertPaired(paired)
			var currentSetting = setting
			do {
				let payload = try await client.pull(macPublicKey: paired.macPublicKey, iphoneIdentity: store.identity(), days: 7, retention: currentSetting, now: Date())
				if let remote = payload.retention {
					let applied = retentionStore.applySynced(remote)
					if applied.setting != currentSetting {
						currentSetting = applied.setting
					}
				}
				let syncedAt = Date()
				let snapshot = SyncedMacSnapshot(macPublicKey: paired.macPublicKey, macName: payload.macName, syncedAt: syncedAt, payload: payload)
				store.upsertSnapshot(snapshot)
				store.pruneSnapshots(policy: currentSetting.policy)
				return PairOutcome(paired: paired, firstSyncError: nil, pairError: nil, setting: currentSetting)
			} catch {
				return PairOutcome(paired: paired, firstSyncError: error.localizedDescription, pairError: nil, setting: currentSetting)
			}
		} catch {
			return PairOutcome(paired: nil, firstSyncError: nil, pairError: error.localizedDescription, setting: setting)
		}
	}
}

@MainActor
final class MacSyncController: ObservableObject {
	static let shared = MacSyncController()

	@Published var pairedMacs: [PairedMac] = []
	@Published var snapshots: [SyncedMacSnapshot] = []
	@Published var discovered: [DiscoveredMac] = []
	@Published var dataVersion = 0
	@Published var isDiscovering = false
	@Published var isSyncing = false
	@Published var statusMessage: String?
	@Published var retentionSetting: RetentionSetting

	private let store = SyncedMacStore.shared
	private let retentionStore = RetentionStore()

	private init() {
		let initial = retentionStore.setting()
		self.retentionSetting = initial
		store.pruneSnapshots(policy: initial.policy)
		reload()
	}

	func reload() {
		pairedMacs = store.pairedMacs()
		snapshots = store.snapshots()
		discovered = SyncPairingFilter.unpaired(discovered: discovered, paired: pairedMacs)
		dataVersion &+= 1
	}

	func discover() async {
		isDiscovering = true
		statusMessage = nil
		let found = await MacSyncWorker.discover()
		let unpaired = SyncPairingFilter.unpaired(discovered: found, paired: pairedMacs)
		discovered = unpaired
		isDiscovering = false
		if found.isEmpty {
			statusMessage = "No Macs found. Turn on iPhone Sync in the Mac app, keep both devices on the same Wi-Fi, and try again."
		} else if unpaired.isEmpty {
			statusMessage = "Every discovered Mac is already paired."
		}
	}

	func requestPairing(for mac: DiscoveredMac) async {
		let client = SyncHTTPClient(transport: NWConnectionSyncTransport(endpoint: mac.endpoint, timeout: 3))
		do {
			_ = try await client.requestPairing()
		} catch {
			statusMessage = "Could not ask the Mac to show its pairing code. Click Show Pairing Code in the Mac app."
		}
	}

	func pair(discovered mac: DiscoveredMac, code: String) async {
		let transport = NWConnectionSyncTransport(endpoint: mac.endpoint, timeout: 8)
		await pair(transport: transport, code: code, macName: mac.name, manualAddress: nil)
	}

	func pairManual(address: String, code: String) async {
		let cleaned = address.trimmingCharacters(in: .whitespacesAndNewlines)
			.replacingOccurrences(of: "http://", with: "")
			.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
		guard !cleaned.isEmpty, let url = URL(string: "http://" + cleaned) else {
			statusMessage = "Enter the Mac address as host:port."
			return
		}
		await pair(transport: URLSessionSyncTransport(baseURL: url, timeout: 8), code: code, macName: "Mac at " + cleaned, manualAddress: cleaned)
	}

	private func pair(transport: any SyncTransport, code: String, macName: String, manualAddress: String?) async {
		isSyncing = true
		defer { isSyncing = false }
		let store = self.store
		let retentionStore = self.retentionStore
		let setting = self.retentionSetting
		let iphoneName = UIDevice.current.name
		let outcome = await MacSyncWorker.pairAndPull(store: store, retentionStore: retentionStore, setting: setting, transport: transport, code: code, iphoneName: iphoneName, macName: macName, manualAddress: manualAddress)
		if outcome.setting != retentionSetting {
			retentionSetting = outcome.setting
		}
		reload()
		if let error = outcome.pairError {
			statusMessage = "Pairing failed: \(error)"
		} else if outcome.paired != nil {
			if let firstError = outcome.firstSyncError {
				statusMessage = "Paired with \(macName), but the first sync failed: \(firstError)"
			} else {
				statusMessage = "Paired with \(macName) and synced Screen Time data."
			}
		}
	}

	func refreshAll(notifyStatus: Bool = true) async -> SyncRefreshResult {
		if isSyncing {
			return SyncRefreshResult(syncedMacs: 0, message: "A sync is already in progress.", syncedAt: nil)
		}
		isSyncing = true
		defer { isSyncing = false }
		let store = self.store
		let retentionStore = self.retentionStore
		let setting = self.retentionSetting
		let outcome = await MacSyncWorker.refreshAll(store: store, retentionStore: retentionStore, setting: setting)
		if outcome.setting != retentionSetting {
			retentionSetting = outcome.setting
		}
		reload()
		if notifyStatus {
			statusMessage = outcome.result.message
		} else if outcome.result.syncedMacs > 0 {
			statusMessage = nil
		}
		return outcome.result
	}

	func setRetention(_ policy: RetentionPolicy) {
		guard policy != retentionSetting.policy else { return }
		do {
			let setting = try retentionStore.setPolicy(policy)
			retentionSetting = setting
		} catch {
			statusMessage = "Could not save retention: \(error.localizedDescription)"
			return
		}
		store.pruneSnapshots(policy: policy)
		reload()
		if !store.pairedMacs().isEmpty {
			Task { _ = await refreshAll() }
		}
	}

	func remove(_ mac: PairedMac) {
		store.removePaired(macPublicKey: mac.macPublicKey)
		reload()
		statusMessage = "Removed \(mac.name)."
	}
}
