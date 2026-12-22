import SwiftUI
import LibreScreenTimeCore

struct UsageCalendarMonthLabel: View {
	let monthStart: Date
	let height: CGFloat
	let width: CGFloat
	let fontSize: CGFloat
	let isActive: Bool
	let calendar: Calendar

	var body: some View {
		let name = UsageCalendar.monthName(startingAt: monthStart, calendar: calendar).uppercased()
		VStack(spacing: 0) {
			ForEach(Array(name.enumerated()), id: \.offset) { _, letter in
				Text(String(letter))
					.font(.system(size: fontSize, weight: .bold, design: .rounded))
					.foregroundStyle(isActive ? Color.primary : Color.secondary)
			}
		}
		.frame(width: width, height: height)
		.overlay {
			if isActive {
				RoundedRectangle(cornerRadius: 8, style: .continuous)
					.strokeBorder(Color.accentColor, lineWidth: 2)
			}
		}
		.accessibilityElement(children: .ignore)
		.accessibilityLabel(UsageCalendar.monthLabel(startingAt: monthStart, calendar: calendar))
	}
}
