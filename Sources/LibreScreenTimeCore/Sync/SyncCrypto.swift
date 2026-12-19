import Foundation
import CryptoKit

public enum SyncError: Error, LocalizedError, Sendable, Equatable {
	case invalidKey
	case invalidPayload
	case decryptionFailed
	case invalidCode
	case pairingUnavailable
	case codeExpired
	case unauthorized
	case replay
	case invalidRequest
	case protocolMismatch
	case httpStatus(Int, String)
	case transport(String)

	public var errorDescription: String? {
		switch self {
		case .invalidKey: return "The sync key is invalid."
		case .invalidPayload: return "The sync payload is invalid."
		case .decryptionFailed: return "The sync payload could not be decrypted."
		case .invalidCode: return "The pairing code is incorrect or expired."
		case .pairingUnavailable: return "Pairing is not active on the Mac. Show a pairing code in the Mac app first."
		case .codeExpired: return "The pairing code or request has expired."
		case .unauthorized: return "This iPhone is not paired with that Mac."
		case .replay: return "The sync request was already used."
		case .invalidRequest: return "The sync request is invalid."
		case .protocolMismatch: return "The Mac uses an unsupported sync protocol version."
		case .httpStatus(let status, let message): return "Sync failed with HTTP \(status): \(message)"
		case .transport(let message): return "Sync connection failed: \(message)"
		}
	}
}

public struct SyncKeyPair: Codable, Sendable, Equatable {
	public var privateKey: String
	public var publicKey: String

	public init(privateKey: String, publicKey: String) {
		self.privateKey = privateKey
		self.publicKey = publicKey
	}

	public static func generate() -> SyncKeyPair {
		let key = Curve25519.KeyAgreement.PrivateKey()
		return SyncKeyPair(
			privateKey: key.rawRepresentation.base64EncodedString(),
			publicKey: key.publicKey.rawRepresentation.base64EncodedString()
		)
	}

	public var publicKeyPrefix: String {
		String(publicKey.filter { $0.isLetter || $0.isNumber }.prefix(8))
	}
}

public struct SyncEncryptedPayload: Codable, Sendable, Equatable {
	public var sealed: String

	public init(sealed: String) {
		self.sealed = sealed
	}
}

public enum SyncCrypto {
	public static let protocolVersion = 1
	public static let serviceType = "_libre-screen-time._tcp"
	public static let syncPort: UInt16 = 47130
	public static let pairingCodeLifetime: TimeInterval = 600
	public static let requestWindow: TimeInterval = 300
	public static let maxDays = 366

	static func hkdf(_ input: SymmetricKey, salt: String, info: String) -> SymmetricKey {
		HKDF<SHA256>.deriveKey(
			inputKeyMaterial: input,
			salt: Data(salt.utf8),
			info: Data(info.utf8),
			outputByteCount: 32
		)
	}

	static func sharedKeyInput(publicKeyA: String, publicKeyB: String) -> String {
		let keys = [publicKeyA, publicKeyB].sorted()
		return "lst-sync-v1|" + keys.joined(separator: "|")
	}

	public static func sharedKey(localIdentity: SyncKeyPair, peerPublicKey: String) throws -> SymmetricKey {
		guard let privateData = Data(base64Encoded: localIdentity.privateKey),
			let peerData = Data(base64Encoded: peerPublicKey),
			let privateKey = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateData),
			let peerKey = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerData) else {
			throw SyncError.invalidKey
		}
		do {
			let secret = try privateKey.sharedSecretFromKeyAgreement(with: peerKey)
			let secretData = secret.withUnsafeBytes { Data($0) }
			return hkdf(
				SymmetricKey(data: secretData),
				salt: "libre-screen-time-sync-v1",
				info: sharedKeyInput(publicKeyA: localIdentity.publicKey, publicKeyB: peerPublicKey)
			)
		} catch {
			throw SyncError.invalidKey
		}
	}

	static func pairingCodeKey(code: String) -> SymmetricKey {
		hkdf(
			SymmetricKey(data: Data(code.utf8)),
			salt: "libre-screen-time-pair-code-v1",
			info: "pair-code-key"
		)
	}

	public static func pairAuth(code: String, role: String, macPublicKey: String, iphonePublicKey: String) -> String {
		let message = Data("pair|v\(protocolVersion)|\(role)|\(macPublicKey)|\(iphonePublicKey)".utf8)
		let mac = HMAC<SHA256>.authenticationCode(for: message, using: pairingCodeKey(code: code))
		return Data(mac).base64EncodedString()
	}

	public static func verifyPairAuth(code: String, role: String, macPublicKey: String, iphonePublicKey: String, authBase64: String) -> Bool {
		guard let provided = Data(base64Encoded: authBase64) else { return false }
		let message = Data("pair|v\(protocolVersion)|\(role)|\(macPublicKey)|\(iphonePublicKey)".utf8)
		return HMAC<SHA256>.isValidAuthenticationCode(provided, authenticating: message, using: pairingCodeKey(code: code))
	}

	public static func pullAAD(macPublicKey: String, iphonePublicKey: String) -> Data {
		Data("lst-sync-v1-pull|\(macPublicKey)|\(iphonePublicKey)".utf8)
	}

	public static func pullResponseAAD(macPublicKey: String, iphonePublicKey: String, requestID: String) -> Data {
		Data("lst-sync-v1-pull-response|\(macPublicKey)|\(iphonePublicKey)|\(requestID)".utf8)
	}

	public static func seal(_ plaintext: Data, key: SymmetricKey, aad: Data) throws -> SyncEncryptedPayload {
		do {
			let nonce = AES.GCM.Nonce()
			let box = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)
			guard let combined = box.combined else { throw SyncError.decryptionFailed }
			return SyncEncryptedPayload(sealed: combined.base64EncodedString())
		} catch let error as SyncError {
			throw error
		} catch {
			throw SyncError.decryptionFailed
		}
	}

	public static func open(_ payload: SyncEncryptedPayload, key: SymmetricKey, aad: Data) throws -> Data {
		guard let combined = Data(base64Encoded: payload.sealed) else { throw SyncError.invalidPayload }
		do {
			let box = try AES.GCM.SealedBox(combined: combined)
			return try AES.GCM.open(box, using: key, authenticating: aad)
		} catch {
			throw SyncError.decryptionFailed
		}
	}

	public static func randomCode() -> String {
		String(format: "%06d", Int.random(in: 0...999_999))
	}

	public static func validatePublicKey(_ base64: String) -> Bool {
		guard let data = Data(base64Encoded: base64), let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: data) else { return false }
		return key.rawRepresentation.count == 32
	}
}
