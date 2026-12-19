import Foundation

public enum TextFormat {
	public static func summary(_ report: UsageReport, title: String? = nil) -> String {
		var lines: [String] = []
		let heading = title ?? "Screen Time"
		let start = TimeSupport.iso8601(report.rangeStart)
		let end = TimeSupport.iso8601(report.rangeEnd)
		lines.append("\(heading) (\(start) to \(end))")
		var totalLine = "Total: \(TimeSupport.formatDuration(report.totalSeconds))"
		if report.totalIsEstimate { totalLine += " (estimate)" }
		lines.append(totalLine)
		if let threshold = report.threshold {
			let answer = threshold.exceeded ? "yes" : "no"
			lines.append("More than \(TimeSupport.formatDuration(threshold.thresholdSeconds)): \(answer) (limit \(TimeSupport.formatDuration(threshold.thresholdSeconds)), total \(TimeSupport.formatDuration(threshold.totalSeconds)))")
		}
		if !report.filters.devices.isEmpty { lines.append("Device filter: " + report.filters.devices.joined(separator: ", ")) }
		if !report.filters.applications.isEmpty { lines.append("Application filter: " + report.filters.applications.joined(separator: ", ")) }
		if !report.filters.websites.isEmpty { lines.append("Website filter: " + report.filters.websites.joined(separator: ", ")) }

		if !report.devices.isEmpty {
			lines.append("")
			lines.append("Devices:")
			for device in report.devices {
				let suffix = device.isEstimate ? " (estimate)" : ""
				lines.append("  \(TimeSupport.formatDuration(device.seconds))  \(device.deviceName) [\(device.platform)]\(suffix)")
			}
		}
		if !report.applications.isEmpty {
			lines.append("")
			lines.append("Applications:")
			for item in report.applications.prefix(20) {
				let suffix = item.isEstimate ? " (estimate)" : ""
				lines.append("  \(TimeSupport.formatDuration(item.seconds))  \(item.name) (\(item.identifier))\(suffix)")
			}
			if report.applications.count > 20 { lines.append("  ... and \(report.applications.count - 20) more") }
		}
		if !report.websites.isEmpty {
			lines.append("")
			lines.append("Websites:")
			for item in report.websites.prefix(20) {
				lines.append("  \(TimeSupport.formatDuration(item.seconds))  \(item.identifier)")
			}
			if report.websites.count > 20 { lines.append("  ... and \(report.websites.count - 20) more") }
		}
		if !report.sources.isEmpty {
			lines.append("")
			lines.append("Sources:")
			for source in report.sources {
				let state = !source.available ? "missing" : (source.readable ? "readable" : "not readable")
				var line = "  \(source.id): \(state)"
				if let count = source.recordCount { line += " (\(count) records)" }
				if !source.note.isEmpty { line += " — \(source.note)" }
				lines.append(line)
			}
		}
		if !report.notes.isEmpty {
			lines.append("")
			for note in report.notes { lines.append("Note: \(note)") }
		}
		return lines.joined(separator: "\n")
	}
}
