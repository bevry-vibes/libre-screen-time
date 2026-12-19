#if os(macOS)
import Foundation
import SQLite3
import Darwin

public enum SQLiteValue: Sendable {
	case null
	case integer(Int64)
	case real(Double)
	case text(String)
	case blob(Data)

	public var string: String? {
		if case .text(let value) = self { return value }
		return nil
	}

	public var double: Double? {
		switch self {
		case .real(let value): return value
		case .integer(let value): return Double(value)
		default: return nil
		}
	}

	public var int: Int64? {
		switch self {
		case .integer(let value): return value
		case .real(let value): return Int64(value)
		default: return nil
		}
	}
}

public struct SQLiteRow {
	let statement: OpaquePointer

	public func column(_ index: Int32) -> SQLiteValue {
		switch sqlite3_column_type(statement, index) {
		case SQLITE_INTEGER:
			return .integer(sqlite3_column_int64(statement, index))
		case SQLITE_FLOAT:
			return .real(sqlite3_column_double(statement, index))
		case SQLITE_TEXT:
			if let pointer = sqlite3_column_text(statement, index) {
				return .text(String(cString: pointer))
			}
			return .null
		case SQLITE_BLOB:
			if let pointer = sqlite3_column_blob(statement, index) {
				let count = Int(sqlite3_column_bytes(statement, index))
				return .blob(Data(bytes: pointer, count: count))
			}
			return .null
		default:
			return .null
		}
	}
}

public final class SQLiteSnapshot {
	public let sourceURL: URL
	private let directory: URL
	private var database: OpaquePointer?

	public init(url: URL) throws {
		self.sourceURL = url
		let fileManager = FileManager.default
		guard fileManager.fileExists(atPath: url.path) else {
			throw LibreScreenTimeError.noDataSources
		}
		let descriptor = open(url.path, O_RDONLY)
		if descriptor < 0 {
			let code = errno
			if code == EACCES || code == EPERM {
				throw LibreScreenTimeError.fullDiskAccessRequired([url.path])
			}
			throw LibreScreenTimeError.noDataSources
		}
		close(descriptor)

		let temp = fileManager.temporaryDirectory.appendingPathComponent("libre-screen-time-\(UUID().uuidString)", isDirectory: true)
		try fileManager.createDirectory(at: temp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		directory = temp
		do {
			for suffix in ["", "-wal", "-shm"] {
				let source = URL(fileURLWithPath: url.path + suffix)
				if fileManager.fileExists(atPath: source.path) {
					try fileManager.copyItem(at: source, to: temp.appendingPathComponent(url.lastPathComponent + suffix))
				}
			}
		} catch {
			try? fileManager.removeItem(at: temp)
			throw Self.map(error, path: url.path)
		}
		let snapshotPath = temp.appendingPathComponent(url.lastPathComponent).path
		var handle: OpaquePointer?
		let result = sqlite3_open_v2(snapshotPath, &handle, SQLITE_OPEN_READONLY, nil)
		guard result == SQLITE_OK, let handle else {
			if let handle { sqlite3_close(handle) }
			try? fileManager.removeItem(at: temp)
			throw LibreScreenTimeError.noDataSources
		}
		database = handle
	}

	deinit {
		if let database { sqlite3_close(database) }
		try? FileManager.default.removeItem(at: directory)
	}

	private static func map(_ error: Error, path: String) -> LibreScreenTimeError {
		let nsError = error as NSError
		if nsError.domain == NSPOSIXErrorDomain && (nsError.code == Int(EACCES) || nsError.code == Int(EPERM)) {
			return .fullDiskAccessRequired([path])
		}
		if nsError.domain == NSCocoaErrorDomain && (nsError.code == NSFileReadNoPermissionError || nsError.code == 257) {
			return .fullDiskAccessRequired([path])
		}
		if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain, underlying.code == Int(EACCES) || underlying.code == Int(EPERM) {
			return .fullDiskAccessRequired([path])
		}
		return .noDataSources
	}

	public func columns(of table: String) -> Set<String> {
		var result = Set<String>()
		let sql = "PRAGMA table_info(\(table))"
		var statement: OpaquePointer?
		guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return result }
		defer { sqlite3_finalize(statement) }
		while sqlite3_step(statement) == SQLITE_ROW {
			if let pointer = sqlite3_column_text(statement, 1) {
				result.insert(String(cString: pointer).uppercased())
			}
		}
		return result
	}

	public func query(_ sql: String, _ bindings: [SQLiteValue] = [], row: (SQLiteRow) -> Void) throws {
		var statement: OpaquePointer?
		guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
			throw LibreScreenTimeError.noDataSources
		}
		defer { sqlite3_finalize(statement) }
		for (index, value) in bindings.enumerated() {
			let position = Int32(index + 1)
			switch value {
			case .null: sqlite3_bind_null(statement, position)
			case .integer(let number): sqlite3_bind_int64(statement, position, number)
			case .real(let number): sqlite3_bind_double(statement, position, number)
			case .text(let text): sqlite3_bind_text(statement, position, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
			case .blob(let data): _ = data.withUnsafeBytes { sqlite3_bind_blob(statement, position, $0.baseAddress, Int32(data.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
			}
		}
		while true {
			let step = sqlite3_step(statement)
			if step == SQLITE_ROW {
				row(SQLiteRow(statement: statement))
			} else if step == SQLITE_DONE {
				break
			} else {
				throw LibreScreenTimeError.noDataSources
			}
		}
	}
}
#endif
