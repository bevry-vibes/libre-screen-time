#if os(macOS)
import Foundation
import Darwin

public struct PermissionFolder: Codable, Sendable, Hashable, Identifiable {
	public var id: String
	public var title: String
	public var path: String
	public var relativePath: String
	public var purpose: String
	public var required: Bool
	public var exists: Bool
	public var readable: Bool

	public init(id: String, title: String, path: String, relativePath: String, purpose: String, required: Bool, exists: Bool, readable: Bool) {
		self.id = id
		self.title = title
		self.path = path
		self.relativePath = relativePath
		self.purpose = purpose
		self.required = required
		self.exists = exists
		self.readable = readable
	}
}

public enum MacPermissions {
	private struct Definition {
		let id: String
		let title: String
		let relativePath: String
		let purpose: String
		let required: Bool
		let probes: [String]
	}

	public static func folders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [PermissionFolder] {
		let definitions: [Definition] = [
			Definition(
				id: "biome",
				title: "Biome",
				relativePath: "Library/Biome",
				purpose: "Application usage, synced device usage, and device metadata from macOS Screen Time.",
				required: true,
				probes: ["Library/Biome/streams/restricted"]
			),
			Definition(
				id: "knowledge",
				title: "Knowledge database",
				relativePath: "Library/Application Support/Knowledge",
				purpose: "Website usage from knowledgeC.db.",
				required: true,
				probes: ["Library/Application Support/Knowledge/knowledgeC.db"]
			),
		]
		return definitions.map { definition in
			let url = home.appendingPathComponent(definition.relativePath, isDirectory: true)
			let probeURLs = definition.probes.map { home.appendingPathComponent($0) }
			let state = folderState(url: url, probeURLs: probeURLs)
			return PermissionFolder(
				id: definition.id,
				title: definition.title,
				path: url.path,
				relativePath: definition.relativePath,
				purpose: definition.purpose,
				required: definition.required,
				exists: state.exists,
				readable: state.readable
			)
		}
	}

	public static func requiredFolderPaths(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
		folders(home: home).filter(\.required).map(\.path)
	}

	public static func missingRequiredFolders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [PermissionFolder] {
		folders(home: home).filter { $0.required && !$0.readable }
	}

	static func folderState(url: URL, probeURLs: [URL]) -> (exists: Bool, readable: Bool) {
		var isDirectory: ObjCBool = false
		let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
		guard exists else { return (false, false) }
		guard canOpen(url.path, directory: true) else { return (true, false) }
		for probe in probeURLs {
			var probeIsDirectory: ObjCBool = false
			guard FileManager.default.fileExists(atPath: probe.path, isDirectory: &probeIsDirectory) else { continue }
			if !canOpen(probe.path, directory: probeIsDirectory.boolValue) {
				return (true, false)
			}
		}
		return (true, true)
	}

	private static func canOpen(_ path: String, directory: Bool) -> Bool {
		let descriptor = open(path, O_RDONLY | (directory ? O_DIRECTORY : 0))
		if descriptor >= 0 {
			close(descriptor)
			return true
		}
		return false
	}
}
#endif
