import Foundation

public enum SEGBEntryState: UInt32, Sendable {
	case written = 1
	case deleted = 3
	case bookkeeping = 4
	case unknown = 0
}

public struct SEGBRecord: Sendable, Equatable {
	public var state: SEGBEntryState
	public var stamp: Date
	public var payload: Data
	public var checksumMatches: Bool

	public init(state: SEGBEntryState, stamp: Date, payload: Data, checksumMatches: Bool) {
		self.state = state
		self.stamp = stamp
		self.payload = payload
		self.checksumMatches = checksumMatches
	}
}

public enum CRC32 {
	private static let table: [UInt32] = {
		var table = [UInt32](repeating: 0, count: 256)
		for index in 0..<256 {
			var value = UInt32(index)
			for _ in 0..<8 {
				if value & 1 == 1 {
					value = 0xEDB88320 ^ (value >> 1)
				} else {
					value >>= 1
				}
			}
			table[index] = value
		}
		return table
	}()

	public static func checksum(_ data: Data) -> UInt32 {
		var crc: UInt32 = 0xFFFFFFFF
		for byte in data {
			crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
		}
		return crc ^ 0xFFFFFFFF
	}
}

public enum SEGBParser {
	public static let dataStart = 0x20
	private static let magic: [UInt8] = [0x53, 0x45, 0x47, 0x42]

	public static func records(in data: Data) -> [SEGBRecord] {
		let bytes = [UInt8](data)
		guard bytes.count >= dataStart, Array(bytes[0..<4]) == magic else { return [] }
		let count = Int(uint32(bytes, at: 4))
		guard count > 0, count * 16 <= bytes.count - dataStart else { return [] }
		var records: [SEGBRecord] = []
		records.reserveCapacity(count)
		var start = dataStart
		for index in 0..<count {
			let trailer = bytes.count - 16 * (index + 1)
			let end = dataStart + Int(uint32(bytes, at: trailer))
			let stateValue = uint32(bytes, at: trailer + 4)
			let stamp = double(bytes, at: trailer + 8)
			guard end >= start + 8, end <= bytes.count - 16 * count else { break }
			let stored = uint32(bytes, at: start)
			let payload = Data(bytes[(start + 8)..<end])
			records.append(SEGBRecord(
				state: SEGBEntryState(rawValue: stateValue) ?? .unknown,
				stamp: TimeSupport.date(coreData: stamp),
				payload: payload,
				checksumMatches: CRC32.checksum(payload) == stored
			))
			start = aligned(end)
		}
		return records
	}

	public static func aligned(_ offset: Int) -> Int {
		(offset + 3) & ~3
	}

	static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
		UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
	}

	static func double(_ bytes: [UInt8], at offset: Int) -> Double {
		var bits: UInt64 = 0
		for shift in 0..<8 {
			bits |= UInt64(bytes[offset + shift]) << (8 * UInt64(shift))
		}
		return Double(bitPattern: bits)
	}
}

public enum BiomeFiles {
	public static func creation(of name: String) -> Date? {
		guard !name.isEmpty, name.allSatisfy(\.isNumber), let micros = UInt64(name) else { return nil }
		return Date(timeIntervalSinceReferenceDate: Double(micros) / 1_000_000)
	}

	public static func relevantNames(_ names: [String], overlapping interval: DateInterval, margin: TimeInterval) -> [String] {
		let dated = names.compactMap { name in creation(of: name).map { (name, $0) } }.sorted { $0.1 < $1.1 }
		let windowStart = interval.start.addingTimeInterval(-margin)
		let windowEnd = interval.end.addingTimeInterval(margin)
		var result: [String] = []
		for (index, file) in dated.enumerated() {
			let next = index + 1 < dated.count ? dated[index + 1].1 : Date.distantFuture
			if file.1 <= windowEnd && next >= windowStart {
				result.append(file.0)
			}
		}
		return result
	}
}
