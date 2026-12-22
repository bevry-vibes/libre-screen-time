import Foundation

public struct HiddenDeviceStore: Sendable {
	public let url: URL

	public init(url: URL = LibreScreenTimePaths.defaultHiddenDevicesURL()) {
		self.url = url
	}

	public func hiddenDeviceIDs() -> Set<String> {
		guard let data = try? Data(contentsOf: url),
			let decoded = try? JSONCoding.decoder().decode([String].self, from: data) else { return [] }
		return Set(decoded.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
	}

	public func isHidden(_ deviceID: String) -> Bool {
		hiddenDeviceIDs().contains(deviceID)
	}

	@discardableResult
	public func setHidden(_ hidden: Bool, for deviceID: String) throws -> Set<String> {
		var ids = hiddenDeviceIDs()
		if hidden {
			ids.insert(deviceID)
		} else {
			ids.remove(deviceID)
		}
		try write(ids)
		return ids
	}

	@discardableResult
	public func hide(_ deviceID: String) throws -> Set<String> {
		try setHidden(true, for: deviceID)
	}

	@discardableResult
	public func unhide(_ deviceID: String) throws -> Set<String> {
		try setHidden(false, for: deviceID)
	}

	private func write(_ ids: Set<String>) throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		let data = try JSONCoding.encode(ids.sorted(), pretty: true)
		try data.write(to: url, options: [.atomic])
		try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
	}
}
