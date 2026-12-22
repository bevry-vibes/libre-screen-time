import SwiftUI
import LibreScreenTimeCore

struct UsageCalendarMonthLabel: View {
	let monthStart: Date
	let height: CGFloat
	let topExpansion: CGFloat
	let bottomExpansion: CGFloat
	let width: CGFloat
	let fontSize: CGFloat
	let isActive: Bool
	let calendar: Calendar
	let onSelect: () -> Void

	private var monthName: String {
		UsageCalendar.monthName(startingAt: monthStart, calendar: calendar).uppercased()
	}

	private var usesStackedLetters: Bool {
		let letters = Array(monthName)
		let required = CGFloat(letters.count) * fontSize * 1.2 + 6
		return height >= required
	}

	var body: some View {
		let name = monthName
		let label = UsageCalendar.monthLabel(startingAt: monthStart, calendar: calendar)
		Button(action: onSelect) {
			Group {
				if usesStackedLetters {
					VStack(spacing: 0) {
						ForEach(Array(name.enumerated()), id: \.offset) { _, letter in
							Text(String(letter))
								.font(.system(size: fontSize, weight: .bold, design: .rounded))
								.foregroundStyle(isActive ? Color.primary : Color.secondary)
						}
					}
				} else {
					Text(name)
						.font(.system(size: fontSize, weight: .bold, design: .rounded))
						.foregroundStyle(isActive ? Color.primary : Color.secondary)
						.lineLimit(1)
						.minimumScaleFactor(0.45)
						.frame(width: max(1, height - 4), height: width)
						.rotationEffect(.degrees(-90))
				}
			}
			.frame(width: width, height: height)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.focusEffectDisabled()
		.overlay {
			if isActive {
				RoundedRectangle(cornerRadius: 8, style: .continuous)
					.strokeBorder(Color.accentColor, lineWidth: 2)
					.frame(width: width, height: height + topExpansion + bottomExpansion)
					.offset(y: (bottomExpansion - topExpansion) / 2)
					.allowsHitTesting(false)
			}
		}
		#if os(macOS)
		.help("Select all visible \(label)")
		#endif
		.accessibilityElement(children: .ignore)
		.accessibilityLabel(label)
		.accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
	}
}
