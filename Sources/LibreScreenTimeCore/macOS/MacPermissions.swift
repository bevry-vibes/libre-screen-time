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
	public static func folders(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [PermissionFolder] {
		let definitions: [(id: String, title: String, relativePath: String, purpose: String, required: Bool)] = [
			("biome-streams", "Biome Screen Time streams", "Library/Biome/streams/restricted", "Application usage and synced device usage from macOS Screen Time.", true),
			("knowledge", "Knowledge database", "Library/Application Support/Knowledge", "Website usage from knowledgeC.db.", true),
			("biome-sync", "Biome sync metadata (optional)", "Library/Biome/sync", "Device names, models, and platforms for synced devices. The app works without this folder.", false),
		]
		return definitions.map { definition in
			let url = home.appendingPathComponent(definition.relativePath, isDirectory: true)
			let state = directoryState(url.path)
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

	static func directoryState(_ path: String) -> (exists: Bool, readable: Bool) {
		var isDirectory: ObjCBool = false
		let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
		guard exists else { return (false, false) }
		let descriptor = open(path, O_RDONLY | O_DIRECTORY)
		if descriptor >= 0 {
			close(descriptor)
			return (true, true)
		}
		return (true, false)
	}
}
#endif
