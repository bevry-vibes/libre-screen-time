import Foundation

let appURL = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
guard appURL.pathExtension == "app" else {
	fputs("login helper is not inside an app bundle: \(Bundle.main.bundleURL.path)\n", stderr)
	exit(1)
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
process.arguments = ["-g", "-a", appURL.path]
do {
	try process.run()
	process.waitUntilExit()
	exit(process.terminationStatus)
} catch {
	fputs("failed to open app: \(error.localizedDescription)\n", stderr)
	exit(1)
}
