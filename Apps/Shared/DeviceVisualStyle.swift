import SwiftUI

enum DeviceColor {
	static func color(for deviceID: String) -> Color {
		let hue = Double(stableHash(deviceID) % 360) / 360.0
		return Color(hue: hue, saturation: 0.68, brightness: 0.82)
	}

	private static func stableHash(_ string: String) -> UInt32 {
		var hash: UInt32 = 2166136261
		for byte in string.utf8 {
			hash ^= UInt32(byte)
			hash = hash &* 16777619
		}
		return hash
	}
}

func platformSymbol(for platform: String) -> String {
	switch platform {
	case "macOS": return "desktopcomputer"
	case "iOS": return "iphone"
	case "iPadOS": return "ipad"
	case "tvOS": return "appletv"
	case "watchOS": return "applewatch"
	case "visionOS": return "visionpro"
	case "HomePod": return "homepod"
	default: return "questionmark.circle"
	}
}

enum ScreenTimePalette {
	static let danger = Color(hue: 0.0, saturation: 0.82, brightness: 0.96)
	static func monthDivider(for colorScheme: ColorScheme) -> Color {
		colorScheme == .dark ? Color.white.opacity(0.22) : Color.gray.opacity(0.32)
	}

	static func heat(ratio: Double, selected: Bool) -> Color {
		let opacity: Double
		switch max(0, min(1, ratio)) {
		case ..<0.2: opacity = 0.24
		case ..<0.4: opacity = 0.38
		case ..<0.6: opacity = 0.52
		case ..<0.8: opacity = 0.66
		default: opacity = 0.82
		}
		return danger.opacity(selected ? min(0.94, opacity + 0.10) : opacity)
	}
}
