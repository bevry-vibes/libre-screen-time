import Foundation
import OpenScreenTimeCore

enum CLIError: Error, LocalizedError {
	case usage(String)

	var errorDescription: String? {
		switch self {
		case .usage(let message): return message
		}
	}
}

struct Arguments {
	static let booleanOptions: Set<String> = ["json", "text", "no-synced", "include-synced", "exit-code", "help", "quiet"]

	var positionals: [String] = []
	var values: [String: [String]] = [:]
	var flags: Set<String> = []

	init(_ arguments: [String]) throws {
		var index = 0
		while index < arguments.count {
			let argument = arguments[index]
			index += 1
			if argument == "--" {
				positionals.append(contentsOf: arguments[index...])
				break
			}
			if argument == "-j" {
				flags.insert("json")
				continue
			}
			if argument == "-t" {
				flags.insert("text")
				continue
			}
			if argument == "-h" {
				flags.insert("help")
				continue
			}
			if argument.hasPrefix("--") {
				let body = String(argument.dropFirst(2))
				if let equal = body.firstIndex(of: "=") {
					let key = String(body[..<equal]).lowercased()
					let value = String(body[body.index(after: equal)...])
					values[key, default: []].append(value)
					continue
				}
				let key = body.lowercased()
				if Self.booleanOptions.contains(key) {
					flags.insert(key)
					continue
				}
				guard index < arguments.count else {
					throw CLIError.usage("Missing value for --\(key).")
				}
				values[key, default: []].append(arguments[index])
				index += 1
				continue
			}
			if argument.hasPrefix("-") && argument.count > 1 {
				throw CLIError.usage("Unknown option: \(argument)")
			}
			positionals.append(argument)
		}
	}

	func flag(_ names: String...) -> Bool {
		names.contains { flags.contains($0) }
	}

	func value(_ names: String...) -> String? {
		for name in names {
			if let value = values[name]?.last { return value }
		}
		return nil
	}

	func list(_ names: String...) -> [String] {
		var result: [String] = []
		for name in names {
			for raw in values[name] ?? [] {
				for part in raw.split(separator: ",") {
					let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
					if !trimmed.isEmpty { result.append(trimmed) }
				}
			}
		}
		return result
	}
}

struct SnapshotSummary: Encodable {
	var path: String
	var generatedAt: String
	var samples: Int
}

enum CLI {
	static let usage = """
	open-screentime \(OpenScreenTimeVersion.string)

	USAGE:
	  open-screentime <command> [options]

	COMMANDS:
	  today        Show Screen Time for today
	  query        Show Screen Time for a date or time range
	  check        Check whether Screen Time is more than a limit
	  apps         List application usage
	  websites     List website usage by domain
	  devices      List devices with Screen Time data
	  status       Report data source availability
	  snapshot     Write a cached usage snapshot
	  serve        Run the local HTTP API server (includes POST /mcp)
	  mcp          Run the MCP server over standard input and output
	  version      Print the version
	  help         Print this help

	QUERY OPTIONS:
	  --date <today|yesterday|YYYY-MM-DD>
	  --start <timestamp> --end <timestamp>
	  --device <id or name>              Repeat or separate with commas
	  --app <bundle id or name>          Repeat or separate with commas
	  --website <domain or URL>          Repeat or separate with commas
	  --no-synced                        Exclude synced devices
	  --json                             Print JSON
	  --text                             Print text (default)

	CHECK OPTIONS:
	  --over <2h|90m|3600s>              Time limit
	  --minutes <n> | --hours <n> | --seconds <n>
	  --exit-code                        Exit 0 when exceeded, 1 when not exceeded

	SERVE OPTIONS:
	  --host <address>                   Default 127.0.0.1
	  --port <port>                      Default \(OpenScreenTimeVersion.defaultHTTPPort)
	  --token <token>                    Bearer token. Defaults to OPEN_SCREENTIME_TOKEN

	EXAMPLES:
	  open-screentime today
	  open-screentime check --over 2h --device "My iPhone"
	  open-screentime check --minutes 90 --app com.apple.Safari --json
	  open-screentime websites --website github.com
	  open-screentime serve --port \(OpenScreenTimeVersion.defaultHTTPPort)
	  open-screentime mcp
	"""

	static func run(arguments: [String]) async -> Int {
		guard let command = arguments.first else {
			print(usage)
			return 0
		}
		if command == "--help" || command == "-h" || command == "help" {
			print(usage)
			return 0
		}
		if command == "--version" || command == "version" {
			print("open-screentime \(OpenScreenTimeVersion.string)")
			return 0
		}
		do {
			let args = try Arguments(Array(arguments.dropFirst()))
			if args.flag("help") {
				print(usage)
				return 0
			}
			switch command {
			case "today":
				return try await runReport(args, title: "Screen Time — today")
			case "query":
				return try await runReport(args, title: nil)
			case "check":
				return try await runCheck(args)
			case "apps":
				return try await runList(args, kind: .applications)
			case "websites":
				return try await runList(args, kind: .websites)
			case "devices":
				return try await runDevices(args)
			case "status":
				return await runStatus(args)
			case "snapshot":
				return try runSnapshot(args)
			case "serve":
				return try await runServe(args)
			case "mcp":
				return await runMCP()
			default:
				throw CLIError.usage("Unknown command: \(command). Run open-screentime help.")
			}
		} catch let error as OpenScreenTimeError {
			writeError(error.localizedDescription)
			if case .fullDiskAccessRequired = error { return 13 }
			return 2
		} catch let error as CLIError {
			writeError(error.localizedDescription)
			return 64
		} catch {
			writeError(error.localizedDescription)
			return 1
		}
	}

	static func writeError(_ message: String) {
		FileHandle.standardError.write(Data("error: \(message)\n".utf8))
	}

	static func makeQuery(_ args: Arguments, requireThreshold: Bool = false) throws -> UsageQuery {
		let threshold = try QueryBuilder.parseThreshold(
			minutes: args.value("minutes", "threshold-minutes"),
			hours: args.value("hours", "threshold-hours"),
			seconds: args.value("seconds", "threshold-seconds"),
			over: args.value("over", "threshold")
		)
		if requireThreshold && threshold == nil {
			throw CLIError.usage("check requires --over, --minutes, --hours, or --seconds.")
		}
		return try QueryBuilder.makeQuery(
			date: args.value("date"),
			start: args.value("start"),
			end: args.value("end"),
			devices: args.list("device", "devices"),
			applications: args.list("app", "application", "applications"),
			websites: args.list("website", "websites"),
			includeSynced: !args.flag("no-synced"),
			thresholdSeconds: threshold
		)
	}

	static func provider() -> MacUsageService {
		MacUsageService()
	}

	static func printJSON<T: Encodable>(_ value: T) throws {
		print(try JSONCoding.encodeString(value, pretty: true))
	}

	static func runReport(_ args: Arguments, title: String?) async throws -> Int {
		let query = try makeQuery(args)
		let report = try await provider().report(for: query)
		if args.flag("json") {
			try printJSON(report)
		} else {
			print(TextFormat.summary(report, title: title))
		}
		return 0
	}

	static func runCheck(_ args: Arguments) async throws -> Int {
		let query = try makeQuery(args, requireThreshold: true)
		let report = try await provider().report(for: query)
		guard let evaluation = report.threshold else {
			throw OpenScreenTimeError.invalidQuery("Threshold evaluation did not run.")
		}
		if args.flag("json") {
			try printJSON(report)
		} else {
			let answer = evaluation.exceeded ? "yes" : "no"
			let estimate = evaluation.certainty == "estimate" ? " (estimate)" : ""
			print("More than \(TimeSupport.formatDuration(evaluation.thresholdSeconds)): \(answer)\(estimate)")
			print("Total: \(TimeSupport.formatDuration(evaluation.totalSeconds))  Limit: \(TimeSupport.formatDuration(evaluation.thresholdSeconds))")
		}
		if args.flag("exit-code") {
			return evaluation.exceeded ? 0 : 1
		}
		return 0
	}

	enum ListKind {
		case applications
		case websites
	}

	static func runList(_ args: Arguments, kind: ListKind) async throws -> Int {
		let query = try makeQuery(args)
		let report = try await provider().report(for: query)
		switch kind {
		case .applications:
			if args.flag("json") {
				try printJSON(report.applications)
			} else if report.applications.isEmpty {
				print("No application usage.")
			} else {
				print("Applications (\(TimeSupport.formatDuration(report.totalSeconds)) total):")
				for item in report.applications {
					let estimate = item.isEstimate ? " (estimate)" : ""
					print("  \(TimeSupport.formatDuration(item.seconds))  \(item.name) (\(item.identifier))\(estimate)")
				}
			}
		case .websites:
			if args.flag("json") {
				try printJSON(report.websites)
			} else if report.websites.isEmpty {
				print("No website usage.")
			} else {
				print("Websites:")
				for item in report.websites {
					print("  \(TimeSupport.formatDuration(item.seconds))  \(item.identifier)")
				}
			}
		}
		return 0
	}

	static func runDevices(_ args: Arguments) async throws -> Int {
		let devices = try await provider().devices()
		if args.flag("json") {
			try printJSON(devices)
		} else {
			for device in devices {
				let local = device.isLocal ? " (this device)" : ""
				print("\(device.name)\(local) [\(device.platform), \(device.model)]  id=\(device.id)")
			}
		}
		return 0
	}

	static func runStatus(_ args: Arguments) async -> Int {
		let sources = await provider().status()
		if args.flag("json") {
			try? printJSON(sources)
		} else {
			for source in sources {
				let state = !source.available ? "missing" : (source.readable ? "readable" : "not readable")
				var line = "\(source.id): \(state)"
				if let count = source.recordCount { line += " (\(count) records)" }
				if !source.note.isEmpty { line += " — \(source.note)" }
				line += "  [\(source.path)]"
				print(line)
			}
		}
		return 0
	}

	static func runSnapshot(_ args: Arguments) throws -> Int {
		let query = try makeQuery(args)
		let service = provider()
		let snapshot = try service.makeSnapshot(in: DateInterval(start: query.start, end: query.end))
		let outputURL: URL
		if let out = args.value("out", "output") {
			outputURL = URL(fileURLWithPath: (out as NSString).expandingTildeInPath)
		} else {
			outputURL = OpenScreenTimePaths.defaultSnapshotURL()
		}
		try SnapshotStore.write(snapshot, to: outputURL)
		if args.flag("json") {
			try printJSON(SnapshotSummary(path: outputURL.path, generatedAt: TimeSupport.iso8601(snapshot.generatedAt), samples: snapshot.samples.count))
		} else {
			print("Wrote \(snapshot.samples.count) samples to \(outputURL.path)")
		}
		return 0
	}

	static func runServe(_ args: Arguments) async throws -> Int {
		let host = args.value("host") ?? "127.0.0.1"
		let portValue = args.value("port") ?? String(OpenScreenTimeVersion.defaultHTTPPort)
		guard let port = UInt16(portValue), port > 0 else {
			throw CLIError.usage("Invalid port: \(portValue)")
		}
		let token = args.value("token") ?? ProcessInfo.processInfo.environment["OPEN_SCREENTIME_TOKEN"]
		let router = HTTPRouter(provider: provider(), token: token)
		let server = HTTPServer(router: router, host: host, port: port)
		try server.start()
		writeError("open-screentime HTTP server listening on http://\(host):\(port)")
		await server.wait()
		return 0
	}

	static func runMCP() async -> Int {
		let handler = MCPHandler(provider: provider())
		let server = MCPStdioServer(handler: handler)
		await server.run()
		return 0
	}
}
