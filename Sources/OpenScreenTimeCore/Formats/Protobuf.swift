import Foundation

public enum ProtobufValue: Sendable, Equatable {
	case varint(UInt64)
	case fixed64(Double)
	case bytes(Data)
}

public enum Protobuf {
	public static func decode(_ data: Data) -> [Int: [ProtobufValue]] {
		var result: [Int: [ProtobufValue]] = [:]
		let bytes = [UInt8](data)
		var index = 0
		while index < bytes.count {
			guard let tag = readVarint(bytes, &index), tag != 0 else { break }
			let fieldNumber = Int(tag >> 3)
			let wireType = Int(tag & 0x7)
			switch wireType {
			case 0:
				guard let value = readVarint(bytes, &index) else { return result }
				result[fieldNumber, default: []].append(.varint(value))
			case 1:
				guard index + 8 <= bytes.count else { return result }
				var bits: UInt64 = 0
				for shift in 0..<8 {
					bits |= UInt64(bytes[index + shift]) << (8 * UInt64(shift))
				}
				index += 8
				result[fieldNumber, default: []].append(.fixed64(Double(bitPattern: bits)))
			case 2:
				guard let length = readVarint(bytes, &index), index + Int(length) <= bytes.count else { return result }
				let slice = Data(bytes[index..<(index + Int(length))])
				index += Int(length)
				result[fieldNumber, default: []].append(.bytes(slice))
			case 5:
				guard index + 4 <= bytes.count else { return result }
				index += 4
			default:
				return result
			}
		}
		return result
	}

	public static func string(_ fields: [Int: [ProtobufValue]], _ number: Int) -> String? {
		guard case .bytes(let data)? = fields[number]?.first else { return nil }
		return String(data: data, encoding: .utf8)
	}

	public static func bytes(_ fields: [Int: [ProtobufValue]], _ number: Int) -> Data? {
		guard case .bytes(let data)? = fields[number]?.first else { return nil }
		return data
	}

	public static func double(_ fields: [Int: [ProtobufValue]], _ number: Int) -> Double? {
		guard case .fixed64(let value)? = fields[number]?.first else { return nil }
		return value
	}

	public static func integer(_ fields: [Int: [ProtobufValue]], _ number: Int) -> UInt64? {
		guard case .varint(let value)? = fields[number]?.first else { return nil }
		return value
	}

	private static func readVarint(_ bytes: [UInt8], _ index: inout Int) -> UInt64? {
		var result: UInt64 = 0
		var shift: UInt64 = 0
		while index < bytes.count {
			let byte = bytes[index]
			index += 1
			result |= UInt64(byte & 0x7f) << shift
			if byte & 0x80 == 0 { return result }
			shift += 7
			if shift > 63 { return nil }
		}
		return nil
	}
}
