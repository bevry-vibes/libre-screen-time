import Foundation
import CryptoKit

public struct SyncInfo: Codable, Sendable, Equatable {
	public var protocolVersion: Int
	public var publicKey: String
	public var pairingAvailable: Bool

	public init(protocolVersion: Int = SyncCrypto.protocolVersion, publicKey: String, pairingAvailable: Bool) {
		self.protocolVersion = protocolVersion
		self.publicKey = publicKey
		self.pairingAvailable = pairingAvailable
	}
}

public struct SyncPairRequest: Codable, Sendable, Equatable {
	public var iphonePublicKey: String
	public var iphoneName: String
	public var auth: String

	public init(iphonePublicKey: String, iphoneName: String, auth: String) {
		self.iphonePublicKey = iphonePublicKey
		self.iphoneName = iphoneName
		self.auth = auth
	}
}

public struct SyncPairResponse: Codable, Sendable, Equatable {
	public var macPublicKey: String
	public var auth: String

	public init(macPublicKey: String, auth: String) {
		self.macPublicKey = macPublicKey
		self.auth = auth
	}
}

public struct SyncPullRequest: Codable, Sendable, Equatable {
	public var iphonePublicKey: String
	public var sealed: String

	public init(iphonePublicKey: String, sealed: String) {
		self.iphonePublicKey = iphonePublicKey
		self.sealed = sealed
	}
}

public struct SyncPullResponse: Codable, Sendable, Equatable {
	public var sealed: String

	public init(sealed: String) {
		self.sealed = sealed
	}
}

public struct SyncPullPlaintext: Codable, Sendable, Equatable {
	public var requestID: String
	public var timestamp: Double
	public var days: Int
	public var retention: RetentionSetting?

	public init(requestID: String, timestamp: Double, days: Int, retention: RetentionSetting? = nil) {
		self.requestID = requestID
		self.timestamp = timestamp
		self.days = days
		self.retention = retention
	}
}

public struct SyncSnapshotPayload: Codable, Sendable {
	public var protocolVersion: Int
	public var generatedAt: Date
	public var macDeviceID: String
	public var macName: String
	public var snapshot: UsageSnapshotFile
	public var retention: RetentionSetting?
	public var deviceAliases: [String: String]?
	public var deviceColors: [String: String]?

	public init(protocolVersion: Int = SyncCrypto.protocolVersion, generatedAt: Date, macDeviceID: String, macName: String, snapshot: UsageSnapshotFile, retention: RetentionSetting? = nil, deviceAliases: [String: String]? = nil, deviceColors: [String: String]? = nil) {
		self.protocolVersion = protocolVersion
		self.generatedAt = generatedAt
		self.macDeviceID = macDeviceID
		self.macName = macName
		self.snapshot = snapshot
		self.retention = retention
		self.deviceAliases = deviceAliases
		self.deviceColors = deviceColors
	}
}

public struct PairingCodeInfo: Codable, Sendable, Equatable {
	public var code: String
	public var expiresAt: Date

	public init(code: String, expiresAt: Date) {
		self.code = code
		self.expiresAt = expiresAt
	}
}

public struct PairedPhone: Codable, Sendable, Equatable, Identifiable {
	public var iphonePublicKey: String
	public var name: String
	public var pairedAt: Date

	public var id: String { iphonePublicKey }

	public init(iphonePublicKey: String, name: String, pairedAt: Date) {
		self.iphonePublicKey = iphonePublicKey
		self.name = name
		self.pairedAt = pairedAt
	}
}

public struct PairedMac: Codable, Sendable, Equatable, Identifiable {
	public var macPublicKey: String
	public var name: String
	public var pairedAt: Date
	public var manualAddress: String?
	public var lastSyncedAt: Date?

	public var id: String { macPublicKey }

	public init(macPublicKey: String, name: String, pairedAt: Date = Date(), manualAddress: String? = nil, lastSyncedAt: Date? = nil) {
		self.macPublicKey = macPublicKey
		self.name = name
		self.pairedAt = pairedAt
		self.manualAddress = manualAddress
		self.lastSyncedAt = lastSyncedAt
	}
}

public struct SyncedMacSnapshot: Codable, Sendable, Identifiable {
	public var macPublicKey: String
	public var macName: String
	public var syncedAt: Date
	public var payload: SyncSnapshotPayload

	public var id: String { macPublicKey }

	public init(macPublicKey: String, macName: String, syncedAt: Date, payload: SyncSnapshotPayload) {
		self.macPublicKey = macPublicKey
		self.macName = macName
		self.syncedAt = syncedAt
		self.payload = payload
	}
}

public struct SyncRefreshResult: Codable, Sendable, Equatable {
	public var syncedMacs: Int
	public var message: String
	public var syncedAt: Date?
	public var errors: [String]?

	public init(syncedMacs: Int, message: String, syncedAt: Date? = nil, errors: [String]? = nil) {
		self.syncedMacs = syncedMacs
		self.message = message
		self.syncedAt = syncedAt
		self.errors = errors
	}
}
