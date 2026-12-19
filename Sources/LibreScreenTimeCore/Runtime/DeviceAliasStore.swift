import Foundation

public struct DeviceAliasStore: Sendable {
	public let url: URL

	public init(url: URL = LibreScreenTimePaths.defaultDeviceAliasesURL()) {
		self.url = url
	}

	public func aliases() -> [String: String] {
		guard let data = try? Data(contentsOf: url),
			let decoded = try? JSONCoding.decoder().decode([String: String].self, from: data) else { return [:] }
		var cleaned: [String: String] = [:]
		for (id, value) in decoded {
			let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
			if !trimmed.isEmpty { cleaned[id] = trimmed }
		}
		return cleaned
	}

	public func alias(for deviceID: String) -> String? {
		aliases()[deviceID]
	}

	@discardableResult
	public func setAlias(_ name: String?, for deviceID: String) throws -> [String: String] {
		var current = aliases()
		let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		if trimmed.isEmpty {
			current.removeValue(forKey: deviceID)
		} else {
			current[deviceID] = String(trimmed.prefix(80))
		}
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		try JSONCoding.encode(current, pretty: true).write(to: url, options: [.atomic])
		try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
		return current
	}
}
