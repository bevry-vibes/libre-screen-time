import Foundation
import Testing
@testable import LibreScreenTimeCore

@Suite struct DeviceColorTests {
	private func temporaryURL(_ suffix: String = "") -> URL {
		FileManager.default.temporaryDirectory.appendingPathComponent("lst-device-colors-\(UUID().uuidString)\(suffix).json")
	}

	@Test func automaticColorsAreDistinctAndDelayBlue() throws {
		let url = temporaryURL()
		defer { try? FileManager.default.removeItem(at: url) }
		let store = DeviceColorStore(url: url)
		let ids = (1...8).map { "device-\($0)" }
		let colors = store.prepare(deviceIDs: ids, seedLegacy: false)
		let nonBlue = DeviceColorPalette.swatches.dropLast()
		let nonBlueHexes = Set(nonBlue.map(\.hex))
		let assigned = ids.compactMap { colors[$0] }
		#expect(assigned.count == 8)
		#expect(Set(assigned).count == 8)
		#expect(assigned.dropLast().allSatisfy { nonBlueHexes.contains($0) })
		#expect(assigned.last == DeviceColorPalette.swatches.last?.hex)
		for (index, left) in assigned.enumerated() {
			for right in assigned[(index + 1)...] {
				#expect(DeviceColorPalette.colorDistance(left, right) >= DeviceColorPalette.minimumDistance)
			}
		}
		for swatch in nonBlue {
			#expect(DeviceColorPalette.normalizeHex(swatch.hex) == swatch.hex)
		}
		let ninth = store.prepare(deviceIDs: ids + ["device-9"], seedLegacy: false)
		#expect(ninth["device-9"] != nil)
		for id in ids {
			#expect(ninth[id] == colors[id])
		}
	}

	@Test func preparedColorsPersistAndStayStable() throws {
		let url = temporaryURL()
		defer { try? FileManager.default.removeItem(at: url) }
		let store = DeviceColorStore(url: url)
		let first = store.prepare(deviceIDs: ["alpha"], seedLegacy: false)
		let second = store.prepare(deviceIDs: ["alpha", "beta"], seedLegacy: false)
		#expect(second["alpha"] == first["alpha"])
		#expect(second["beta"] != nil)
		#expect(second["beta"] != first["alpha"])
		let reloaded = DeviceColorStore(url: url)
		#expect(reloaded.colors() == second)
		let third = store.prepare(deviceIDs: ["alpha", "beta", "gamma"], seedLegacy: false)
		#expect(third["alpha"] == second["alpha"])
		#expect(third["beta"] == second["beta"])
		#expect(third["gamma"] != nil)
	}

	@Test func legacySeedPreservesExistingColorsBeforePaletteAssignment() throws {
		let url = temporaryURL()
		defer { try? FileManager.default.removeItem(at: url) }
		let store = DeviceColorStore(url: url)
		let legacyIDs = ["local", "phone-legacy"]
		let seeded = store.prepare(deviceIDs: legacyIDs, seedLegacy: true)
		for id in legacyIDs {
			#expect(seeded[id] == DeviceColorPalette.legacyHex(for: id))
		}
		let extended = store.prepare(deviceIDs: legacyIDs + ["new-device"], seedLegacy: true)
		for id in legacyIDs {
			#expect(extended[id] == seeded[id])
		}
		let newColor = try #require(extended["new-device"])
		#expect(newColor != seeded["local"])
		#expect(newColor != seeded["phone-legacy"])
		for id in legacyIDs {
			#expect(DeviceColorPalette.colorDistance(newColor, seeded[id] ?? "") >= DeviceColorPalette.minimumDistance)
		}
		#expect(DeviceColorStore(url: url).colors() == extended)
	}

	@Test func manualColorSelectionOnlyChangesChosenDevice() throws {
		let url = temporaryURL()
		defer { try? FileManager.default.removeItem(at: url) }
		let store = DeviceColorStore(url: url)
		let initial = store.prepare(deviceIDs: ["one", "two"], seedLegacy: false)
		let replacement = DeviceColorPalette.swatches.first { $0.hex != initial["one"] }?.hex ?? "#D97A20"
		let updated = try store.setColor(replacement, for: "one")
		#expect(updated["one"] == replacement)
		#expect(updated["two"] == initial["two"])
		#expect(DeviceColorStore(url: url).colors() == updated)
		#expect(throws: DeviceColorError.invalidHex("nope")) {
			try store.setColor("nope", for: "one")
		}
	}

	@Test func syncedSnapshotsCarryDeviceColors() throws {
		let url = temporaryURL("-sync")
		defer { try? FileManager.default.removeItem(at: url) }
		let store = SyncedMacStore(url: url)
		let mac = PairedMac(macPublicKey: "macpub", name: "Test Mac")
		let devices = [
			DeviceInfo(id: "mac-abc12345", name: "Test Mac", model: "Mac", platform: "macOS", isLocal: false),
			DeviceInfo(id: "phone-1", name: "Synced iPhone", model: "24C101", platform: "iOS", isLocal: false),
		]
		let first = SyncSnapshotPayload(
			generatedAt: TestSupport.date("2026-12-22T10:00:00Z"),
			macDeviceID: "mac-abc12345",
			macName: "Test Mac",
			snapshot: UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-22T10:00:00Z"), samples: [], devices: devices),
			deviceColors: ["mac-abc12345": "#d97a20", "phone-1": "#8854D0"]
		)
		store.upsertPaired(mac)
		store.upsertSnapshot(SyncedMacSnapshot(macPublicKey: "macpub", macName: "Test Mac", syncedAt: TestSupport.date("2026-12-22T10:05:00Z"), payload: first))
		let combined = try #require(store.combinedSnapshot())
		#expect(combined.deviceColors["mac-abc12345"] == "#D97A20")
		#expect(combined.deviceColors["phone-1"] == "#8854D0")
		let second = SyncSnapshotPayload(
			generatedAt: TestSupport.date("2026-12-22T11:00:00Z"),
			macDeviceID: "mac-abc12345",
			macName: "Test Mac",
			snapshot: UsageSnapshotFile(generatedAt: TestSupport.date("2026-12-22T11:00:00Z"), samples: [], devices: devices),
			deviceColors: ["mac-abc12345": "#D97A20", "phone-1": "#2E9E5B"]
		)
		store.upsertSnapshot(SyncedMacSnapshot(macPublicKey: "macpub", macName: "Test Mac", syncedAt: TestSupport.date("2026-12-22T11:05:00Z"), payload: second))
		let updated = try #require(store.combinedSnapshot())
		#expect(updated.deviceColors["mac-abc12345"] == "#D97A20")
		#expect(updated.deviceColors["phone-1"] == "#2E9E5B")
	}
}
