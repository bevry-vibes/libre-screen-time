import Foundation

public enum DeviceColorError: Error, LocalizedError, Equatable {
	case invalidHex(String)

	public var errorDescription: String? {
		switch self {
		case .invalidHex(let value):
			return "Invalid device color: \(value)"
		}
	}
}

public struct DeviceColorSwatch: Codable, Sendable, Hashable, Identifiable {
	public let hex: String
	public let name: String

	public var id: String { hex }

	public init(hex: String, name: String) {
		self.hex = hex
		self.name = name
	}
}

public enum DeviceColorPalette {
	/// Swatches offered in the device color picker. Blue comes last and is only used
	/// automatically after the non-blue swatches are exhausted.
	public static let swatches: [DeviceColorSwatch] = [
		DeviceColorSwatch(hex: "#D97A20", name: "Orange"),
		DeviceColorSwatch(hex: "#D9B414", name: "Gold"),
		DeviceColorSwatch(hex: "#8FB92B", name: "Lime"),
		DeviceColorSwatch(hex: "#2E9E5B", name: "Green"),
		DeviceColorSwatch(hex: "#179B99", name: "Teal"),
		DeviceColorSwatch(hex: "#8854D0", name: "Purple"),
		DeviceColorSwatch(hex: "#C24BA3", name: "Magenta"),
		DeviceColorSwatch(hex: "#3B77DB", name: "Blue"),
	]

	/// Minimum perceptual Lab distance used when assigning colors automatically.
	public static let minimumDistance: Double = 24

	public static func normalizeHex(_ raw: String?) -> String? {
		guard let raw else { return nil }
		var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
		if value.hasPrefix("#") { value.removeFirst() }
		guard value.count == 6, value.allSatisfy({ $0.isHexDigit }) else { return nil }
		return "#" + value
	}

	public static func legacyHex(for deviceID: String) -> String {
		let hue = Double(stableHash(deviceID) % 360) / 360.0
		return hex(hue: hue, saturation: 0.68, brightness: 0.82)
	}

	public static func assignedHex(for deviceID: String, existingColors: [String]) -> String {
		let existing = Array(Set(existingColors.compactMap { normalizeHex($0) }))
		let nonBlue = Array(swatches.dropLast())
		let available = nonBlue.filter { swatch in
			existing.allSatisfy { colorDistance(swatch.hex, $0) >= minimumDistance }
		}
		if !available.isEmpty {
			let index = Int(UInt64(stableHash(deviceID)) % UInt64(available.count))
			return available[index].hex
		}
		if let blue = swatches.last, existing.allSatisfy({ colorDistance(blue.hex, $0) >= minimumDistance }) {
			return blue.hex
		}
		let offset = Int(UInt64(stableHash(deviceID)) % UInt64(swatches.count))
		let rotated = Array(swatches[offset...]) + Array(swatches[..<offset])
		var best = rotated[0].hex
		var bestDistance = -1.0
		for swatch in rotated {
			let minimum: Double
			if existing.isEmpty {
				minimum = Double.greatestFiniteMagnitude
			} else {
				minimum = existing.map { colorDistance(swatch.hex, $0) }.min() ?? 0
			}
			if minimum > bestDistance + 0.0001 {
				bestDistance = minimum
				best = swatch.hex
			}
		}
		return best
	}

	/// CIE76 Lab distance between two normalized hex colors.
	public static func colorDistance(_ lhs: String, _ rhs: String) -> Double {
		guard let left = labComponents(for: lhs), let right = labComponents(for: rhs) else { return 0 }
		let dl = left.l - right.l
		let da = left.a - right.a
		let db = left.b - right.b
		return sqrt(dl * dl + da * da + db * db)
	}

	public static func luminance(for hex: String) -> Double {
		guard let components = rgbComponents(for: hex) else { return 0 }
		return 0.2126 * components.r + 0.7152 * components.g + 0.0722 * components.b
	}

	private static func stableHash(_ string: String) -> UInt32 {
		var hash: UInt32 = 2166136261
		for byte in string.utf8 {
			hash ^= UInt32(byte)
			hash = hash &* 16777619
		}
		return hash
	}

	private static func hex(hue: Double, saturation: Double, brightness: Double) -> String {
		let h = max(0, min(1, hue)) * 6
		let sector = Int(floor(h)) % 6
		let fraction = h - floor(h)
		let p = brightness * (1 - saturation)
		let q = brightness * (1 - saturation * fraction)
		let t = brightness * (1 - saturation * (1 - fraction))
		let (r, g, b): (Double, Double, Double)
		switch sector {
		case 0: (r, g, b) = (brightness, t, p)
		case 1: (r, g, b) = (q, brightness, p)
		case 2: (r, g, b) = (p, brightness, t)
		case 3: (r, g, b) = (p, q, brightness)
		case 4: (r, g, b) = (t, p, brightness)
		default: (r, g, b) = (brightness, p, q)
		}
		return String(format: "#%02X%02X%02X", Int((max(0, min(1, r)) * 255).rounded()), Int((max(0, min(1, g)) * 255).rounded()), Int((max(0, min(1, b)) * 255).rounded()))
	}

	private static func rgbComponents(for raw: String) -> (r: Double, g: Double, b: Double)? {
		guard let hex = normalizeHex(raw) else { return nil }
		let value = hex.dropFirst()
		guard let number = UInt32(value, radix: 16) else { return nil }
		let r = Double((number >> 16) & 0xFF) / 255
		let g = Double((number >> 8) & 0xFF) / 255
		let b = Double(number & 0xFF) / 255
		return (r, g, b)
	}

	private static func labComponents(for raw: String) -> (l: Double, a: Double, b: Double)? {
		guard let rgb = rgbComponents(for: raw) else { return nil }
		func linear(_ component: Double) -> Double {
			component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
		}
		let r = linear(rgb.r)
		let g = linear(rgb.g)
		let b = linear(rgb.b)
		let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
		let y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
		let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
		func f(_ value: Double) -> Double {
			value > 0.008856 ? pow(value, 1.0 / 3.0) : 7.787 * value + 16.0 / 116.0
		}
		let fx = f(x)
		let fy = f(y)
		let fz = f(z)
		return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
	}
}

public final class DeviceColorStore: @unchecked Sendable {
	private struct Persisted: Codable {
		var legacySeeded: Bool
		var colors: [String: String]
	}

	public let url: URL
	private let lock = NSLock()
	private var state: Persisted

	public init(url: URL = LibreScreenTimePaths.defaultDeviceColorsURL()) {
		self.url = url
		if let data = try? Data(contentsOf: url), let decoded = try? JSONCoding.decoder().decode(Persisted.self, from: data) {
			var cleaned: [String: String] = [:]
			for (id, hex) in decoded.colors where !id.isEmpty {
				guard let normalized = DeviceColorPalette.normalizeHex(hex) else { continue }
				cleaned[id] = normalized
			}
			self.state = Persisted(legacySeeded: decoded.legacySeeded, colors: cleaned)
		} else {
			self.state = Persisted(legacySeeded: false, colors: [:])
		}
	}

	public func colors() -> [String: String] {
		lock.lock()
		defer { lock.unlock() }
		return state.colors
	}

	public func color(for deviceID: String) -> String? {
		lock.lock()
		defer { lock.unlock() }
		return state.colors[deviceID]
	}

	/// Ensures every listed device has a persisted color. On an existing install the
	/// first call seeds the colors devices already display; later calls assign new
	/// devices from the palette, avoiding every existing device color.
	@discardableResult
	public func prepare(deviceIDs: [String], seedLegacy: Bool) -> [String: String] {
		lock.lock()
		let ids = Array(Set(deviceIDs.filter { !$0.isEmpty })).sorted()
		var changed = false
		if !state.legacySeeded {
			if !ids.isEmpty {
				if seedLegacy {
					for id in ids where state.colors[id] == nil {
						state.colors[id] = DeviceColorPalette.legacyHex(for: id)
					}
				}
				state.legacySeeded = true
				changed = true
			} else if !seedLegacy {
				state.legacySeeded = true
				changed = true
			}
		}
		for id in ids where state.colors[id] == nil {
			state.colors[id] = DeviceColorPalette.assignedHex(for: id, existingColors: Array(state.colors.values))
			changed = true
		}
		if changed { try? writeLocked() }
		let result = state.colors
		lock.unlock()
		return result
	}

	@discardableResult
	public func setColor(_ hex: String?, for deviceID: String) throws -> [String: String] {
		lock.lock()
		defer { lock.unlock() }
		if let hex {
			guard let normalized = DeviceColorPalette.normalizeHex(hex) else {
				throw DeviceColorError.invalidHex(hex)
			}
			state.colors[deviceID] = normalized
		} else {
			state.colors.removeValue(forKey: deviceID)
		}
		try writeLocked()
		return state.colors
	}

	private func writeLocked() throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		let data = try JSONCoding.encode(state, pretty: true)
		try data.write(to: url, options: [.atomic])
		try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
	}
}
