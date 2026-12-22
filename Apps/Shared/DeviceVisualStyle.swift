import SwiftUI
import LibreScreenTimeCore

enum DeviceColor {
	static func hex(for deviceID: String, colors: [String: String]) -> String {
		if let stored = colors[deviceID], let normalized = DeviceColorPalette.normalizeHex(stored) {
			return normalized
		}
		return DeviceColorPalette.legacyHex(for: deviceID)
	}

	static func color(for deviceID: String, colors: [String: String] = [:]) -> Color {
		color(hex: hex(for: deviceID, colors: colors))
	}

	static func color(hex: String) -> Color {
		guard let normalized = DeviceColorPalette.normalizeHex(hex) else { return .accentColor }
		let value = normalized.dropFirst()
		guard let number = UInt32(value, radix: 16) else { return .accentColor }
		let red = Double((number >> 16) & 0xFF) / 255
		let green = Double((number >> 8) & 0xFF) / 255
		let blue = Double(number & 0xFF) / 255
		return Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
	}
}

struct DeviceColorSwatchPicker: View {
	let deviceName: String
	let selectedHex: String
	let onSelect: (String) -> Void

	private let columns = Array(repeating: GridItem(.fixed(32), spacing: 8), count: 4)

	var body: some View {
		let selected = DeviceColorPalette.normalizeHex(selectedHex)
		VStack(alignment: .leading, spacing: 10) {
			Text(deviceName)
				.font(.caption.weight(.semibold))
				.foregroundStyle(.secondary)
				.lineLimit(1)
			LazyVGrid(columns: columns, spacing: 8) {
				ForEach(DeviceColorPalette.swatches) { swatch in
					let isSelected = selected == swatch.hex
					Button {
						onSelect(swatch.hex)
					} label: {
						ZStack {
							Circle()
								.fill(DeviceColor.color(hex: swatch.hex))
								.frame(width: 22, height: 22)
							if isSelected {
								Image(systemName: "checkmark")
									.font(.system(size: 9, weight: .bold))
									.foregroundStyle(DeviceColorPalette.luminance(for: swatch.hex) > 0.55 ? Color.black.opacity(0.72) : Color.white)
							}
						}
						.frame(width: 32, height: 32)
						.overlay {
							Circle()
								.strokeBorder(isSelected ? Color.primary.opacity(0.55) : Color.primary.opacity(0.10), lineWidth: isSelected ? 2 : 1)
						}
					}
					.buttonStyle(.plain)
					#if os(macOS)
					.help(swatch.name)
					#endif
					.accessibilityLabel(swatch.name)
					.accessibilityAddTraits(isSelected ? .isSelected : [])
				}
			}
		}
		.padding(12)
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
