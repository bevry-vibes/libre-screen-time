import Darwin
import Foundation
import ServiceManagement

enum LoginAgent {
	static let plistName = "com.bevry.libre-screen-time.login.plist"

	private static var service: SMAppService {
		SMAppService.agent(plistName: plistName)
	}

	static func handleCommandLineIfRequested() {
		guard let command = CommandLine.arguments.dropFirst().first else { return }
		switch command {
		case "--register-login-agent":
			register()
		case "--unregister-login-agent":
			unregister()
		case "--login-agent-status":
			print("login agent status: \(describe(service.status))")
			exit(0)
		default:
			return
		}
	}

	private static func register() -> Never {
		let service = service
		let before = service.status
		print("login agent status before: \(describe(before))")
		do {
			if before == .enabled {
				try service.unregister()
			}
			try service.register()
			let status = service.status
			print("login agent registered: \(describe(status))")
			if status == .enabled {
				exit(0)
			}
			fputs("login agent is not enabled; approve it in System Settings > General > Login Items & Extensions\n", stderr)
			exit(1)
		} catch {
			fputs("failed to register login agent: \(error.localizedDescription)\n", stderr)
			exit(1)
		}
	}

	private static func unregister() -> Never {
		let service = service
		do {
			if service.status == .enabled || service.status == .requiresApproval {
				try service.unregister()
			}
			print("login agent unregistered")
			exit(0)
		} catch {
			fputs("failed to unregister login agent: \(error.localizedDescription)\n", stderr)
			exit(1)
		}
	}

	private static func describe(_ status: SMAppService.Status) -> String {
		switch status {
		case .notRegistered: return "not registered"
		case .enabled: return "enabled"
		case .requiresApproval: return "requires approval"
		case .notFound: return "not found"
		@unknown default: return "unknown (\(status.rawValue))"
		}
	}
}
