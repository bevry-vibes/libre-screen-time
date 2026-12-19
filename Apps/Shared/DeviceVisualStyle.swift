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
