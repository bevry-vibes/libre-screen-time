import SwiftUI
import UIKit

enum IOSDesign {
	static let pagePadding: CGFloat = 20
	static let cardPadding: CGFloat = 16
	static let cardRadius: CGFloat = 20
	static let sectionSpacing: CGFloat = 24
	static let maxContentWidth: CGFloat = 680
}

enum IOSFormat {
	static func duration(_ seconds: Double) -> String {
		let total = Int(max(0, seconds).rounded())
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		if hours > 0 { return "\(hours)h \(String(format: "%02d", minutes))m" }
		if minutes > 0 { return "\(minutes)m" }
		return "\(total)s"
	}
}

struct IOSPage<Content: View>: View {
	private let content: Content

	init(@ViewBuilder content: () -> Content) {
		self.content = content()
	}

	var body: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				content
			}
			.frame(maxWidth: IOSDesign.maxContentWidth, alignment: .leading)
			.padding(.horizontal, IOSDesign.pagePadding)
			.padding(.top, 8)
			.padding(.bottom, 48)
			.frame(maxWidth: .infinity)
		}
		.scrollDismissesKeyboard(.interactively)
		.background(Color(.systemGroupedBackground).ignoresSafeArea())
	}
}

struct IOSPageHeader: View {
	let title: String
	let subtitle: String

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(title)
				.font(.largeTitle.bold())
				.foregroundStyle(.primary)
			Text(subtitle)
				.font(.subheadline)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

struct IOSSectionTitle: View {
	let title: String
	var detail: String? = nil

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 8) {
			Text(title)
				.font(.title3.bold())
			if let detail {
				Text(detail)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Spacer(minLength: 0)
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

struct IOSCard<Content: View>: View {
	private let padding: CGFloat
	private let content: Content

	init(padding: CGFloat = IOSDesign.cardPadding, @ViewBuilder content: () -> Content) {
		self.padding = padding
		self.content = content()
	}

	var body: some View {
		content
			.padding(padding)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: IOSDesign.cardRadius, style: .continuous))
			.clipShape(RoundedRectangle(cornerRadius: IOSDesign.cardRadius, style: .continuous))
			.overlay {
				RoundedRectangle(cornerRadius: IOSDesign.cardRadius, style: .continuous)
					.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
			}
	}
}

struct IOSBadge: View {
	let text: String
	var color: Color = .accentColor

	var body: some View {
		Text(text)
			.font(.caption2.weight(.semibold))
			.padding(.horizontal, 8)
			.padding(.vertical, 3)
			.foregroundStyle(color)
			.background(color.opacity(0.16), in: Capsule())
	}
}

struct IOSStatusRow: View {
	let title: String
	let value: String
	var valueColor: Color = .secondary

	var body: some View {
		HStack(alignment: .firstTextBaseline, spacing: 12) {
			Text(title)
				.foregroundStyle(.primary)
			Spacer(minLength: 8)
			Text(value)
				.foregroundStyle(valueColor)
				.multilineTextAlignment(.trailing)
		}
		.font(.subheadline)
	}
}

struct IOSField: View {
	let title: String
	@Binding var text: String
	var keyboardType: UIKeyboardType = .default
	var autocapitalization: TextInputAutocapitalization = .sentences
	var autocorrectionDisabled = false

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(title)
				.font(.caption.weight(.semibold))
				.foregroundStyle(.secondary)
			TextField("", text: $text)
				.keyboardType(keyboardType)
				.textInputAutocapitalization(autocapitalization)
				.autocorrectionDisabled(autocorrectionDisabled)
				.accessibilityLabel(title)
				.padding(.horizontal, 12)
				.padding(.vertical, 11)
				.background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
		}
	}
}

struct IOSInfoNote: View {
	let systemImage: String
	let text: String
	var color: Color = .secondary

	var body: some View {
		HStack(alignment: .top, spacing: 10) {
			Image(systemName: systemImage)
				.font(.footnote)
				.foregroundStyle(color)
				.frame(width: 18, alignment: .center)
			Text(text)
				.font(.caption)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
		}
	}
}
