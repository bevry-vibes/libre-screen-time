import SwiftUI
import AppKit

@MainActor
final class PairingWindowController {
	static let shared = PairingWindowController()
	private var window: NSWindow?

	func show(model: AppModel) {
		if window == nil {
			let view = PairingWindowView(onClose: { [weak self] in self?.close() })
				.environmentObject(model)
			let controller = NSHostingController(rootView: view)
			let window = NSWindow(contentViewController: controller)
			window.title = "Pair with iPhone"
			window.styleMask = [.titled, .closable]
			window.isReleasedWhenClosed = false
			window.setContentSize(NSSize(width: 420, height: 320))
			window.center()
			self.window = window
		}
		NSApp.activate(ignoringOtherApps: true)
		window?.makeKeyAndOrderFront(nil)
	}

	func close() {
		window?.close()
	}
}

private struct PairingWindowView: View {
	@EnvironmentObject var model: AppModel
	let onClose: () -> Void

	var body: some View {
		VStack(spacing: 14) {
			if let code = model.pairingCode {
				Image(systemName: "iphone.gen3")
					.font(.system(size: 34))
					.foregroundStyle(.tint)
				Text("Pair with iPhone")
					.font(.title2.bold())
				Text("On the iPhone, open Libre Screen Time > Mac Sync, tap Pair, and enter this code:")
					.font(.callout)
					.foregroundStyle(.secondary)
					.multilineTextAlignment(.center)
				Text(code.code)
					.font(.system(size: 48, weight: .bold, design: .monospaced))
					.textSelection(.enabled)
				Text("Expires at \(code.expiresAt.formatted(date: .omitted, time: .standard)).")
					.font(.caption)
					.foregroundStyle(.secondary)
				HStack {
					Button("New Code") { model.showPairingCode() }
					Button("Cancel") {
						model.cancelPairingCode()
						onClose()
					}
				}
			} else {
				Image(systemName: "key")
					.font(.system(size: 34))
					.foregroundStyle(.secondary)
				Text("No active pairing code")
					.font(.title2.bold())
				if model.pairedPhones.isEmpty {
					Text("Tap Pair on the iPhone again or show a new pairing code.")
						.font(.callout)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
				} else {
					Text("Paired iPhones: " + model.pairedPhones.map(\.name).joined(separator: ", ") + ". If you just paired, the iPhone now lists this Mac under Paired Macs.")
						.font(.callout)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.center)
				}
				HStack {
					Button("Show Pairing Code") { model.showPairingCode() }
					Button("Close") { onClose() }
				}
			}
		}
		.padding(24)
		.frame(minWidth: 380, minHeight: 280)
	}
}
