import Foundation
import SQLite3
@testable import LibreScreenTimeCore

extension Data {
	func appendingProtobuf(_ other: Data) -> Data {
		var copy = self
		copy.append(other)
		return copy
	}
}

enum TestSupport {
	static func date(_ iso: String) -> Date {
		TimeSupport.parseTimestamp(iso)!
	}

	static func sample(_ kind: UsageKind = .application, id: String, name: String? = nil, start: String, end: String, device: String = DeviceInfo.localID, deviceName: String? = nil, source: String = "test", isEstimate: Bool = false, browserID: String? = nil, category: String? = nil) -> UsageSample {
		UsageSample(kind: kind, identifier: id, name: name, category: category, browserID: browserID, deviceID: device, deviceName: deviceName, start: date(start), end: date(end), source: source, isEstimate: isEstimate)
	}
}

enum ProtobufEncoder {
	static func varint(_ value: UInt64) -> Data {
		var result = Data()
		var remaining = value
		repeat {
			var byte = UInt8(remaining & 0x7f)
			remaining >>= 7
			if remaining != 0 { byte |= 0x80 }
			result.append(byte)
		} while remaining != 0
		return result
	}

	static func fieldVarint(_ field: Int, _ value: UInt64) -> Data {
		var data = varint(UInt64(field << 3))
		data.append(varint(value))
		return data
	}

	static func fieldDouble(_ field: Int, _ value: Double) -> Data {
		var data = varint(UInt64((field << 3) | 1))
		var bits = value.bitPattern.littleEndian
		withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
		return data
	}

	static func fieldBytes(_ field: Int, _ value: Data) -> Data {
		var data = varint(UInt64((field << 3) | 2))
		data.append(varint(UInt64(value.count)))
		data.append(value)
		return data
	}

	static func fieldString(_ field: Int, _ value: String) -> Data {
		fieldBytes(field, Data(value.utf8))
	}
}

enum SEGBBuilder {
	struct Entry {
		var payload: Data
		var state: UInt32
		var stamp: Double
		var corruptChecksum: Bool = false
	}

	static func appendUInt32(_ data: inout Data, _ value: UInt32) {
		var little = value.littleEndian
		withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
	}

	static func appendDouble(_ data: inout Data, _ value: Double) {
		var bits = value.bitPattern.littleEndian
		withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
	}

	static func build(entries: [Entry], creation: Date = Date(timeIntervalSinceReferenceDate: 0)) -> Data {
		var data = Data()
		data.append(contentsOf: [0x53, 0x45, 0x47, 0x42])
		appendUInt32(&data, UInt32(entries.count))
		appendDouble(&data, creation.timeIntervalSinceReferenceDate)
		data.append(Data(count: 16))
		var ends: [UInt32] = []
		var states: [UInt32] = []
		var stamps: [Double] = []
		for entry in entries {
			let checksum = CRC32.checksum(entry.payload) ^ (entry.corruptChecksum ? 1 : 0)
			appendUInt32(&data, checksum)
			appendUInt32(&data, 0)
			data.append(entry.payload)
			ends.append(UInt32(data.count - 0x20))
			while data.count % 4 != 0 { data.append(0) }
			states.append(entry.state)
			stamps.append(entry.stamp)
		}
		for index in stride(from: entries.count - 1, through: 0, by: -1) {
			appendUInt32(&data, ends[index])
			appendUInt32(&data, states[index])
			appendDouble(&data, stamps[index])
		}
		return data
	}
}

enum SQLiteFixture {
	static func createKnowledgeDatabase(at url: URL, statements: [String]) throws {
		try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
		var database: OpaquePointer?
		guard sqlite3_open(url.path, &database) == SQLITE_OK, let database else {
			throw NSError(domain: "fixture", code: 1)
		}
		defer { sqlite3_close(database) }
		for statement in statements {
			var errorPointer: UnsafeMutablePointer<CChar>?
			if sqlite3_exec(database, statement, nil, nil, &errorPointer) != SQLITE_OK {
				let message = errorPointer.map { String(cString: $0) } ?? "unknown"
				sqlite3_free(errorPointer)
				throw NSError(domain: "fixture", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
			}
		}
	}
}

struct FakeProvider: UsageReporting {
	var samples: [UsageSample] = []
	var devices: [DeviceInfo] = [DeviceInfo(id: DeviceInfo.localID, name: "Test Mac", model: "Mac", platform: "macOS", isLocal: true)]
	var sources: [SourceStatus] = []
	var suggestionsValue: UsageSuggestions = .empty
	var error: LibreScreenTimeError?

	func report(for query: UsageQuery) async throws -> UsageReport {
		if let error { throw error }
		return UsageAnalytics.report(samples: samples, devices: devices, query: query, sources: sources, generatedAt: TestSupport.date("2026-12-19T10:00:00Z"))
	}

	func devices() async throws -> [DeviceInfo] {
		if let error { throw error }
		return devices
	}

	func status() async -> [SourceStatus] {
		sources
	}

	func suggestions() async -> UsageSuggestions {
		suggestionsValue
	}
}
