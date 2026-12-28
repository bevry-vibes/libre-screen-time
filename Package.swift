// swift-tools-version: 6.4
import PackageDescription

let package = Package(
	name: "LibreScreenTime",
	platforms: [.macOS(.v27), .iOS(.v27)],
	products: [
		.library(name: "LibreScreenTimeCore", targets: ["LibreScreenTimeCore"]),
		.executable(name: "libre-screen-time", targets: ["LibreScreenTimeCLI"]),
		.executable(name: "libre-screen-time-login", targets: ["LibreScreenTimeLogin"]),
	],
	targets: [
		.target(
			name: "LibreScreenTimeCore",
			path: "Sources/LibreScreenTimeCore",
			linkerSettings: [
				.linkedFramework("Network"),
			]
		),
		.executableTarget(
			name: "LibreScreenTimeCLI",
			dependencies: ["LibreScreenTimeCore"],
			path: "Sources/LibreScreenTimeCLI"
		),
		.executableTarget(
			name: "LibreScreenTimeLogin",
			path: "Sources/LibreScreenTimeLogin"
		),
		.testTarget(
			name: "LibreScreenTimeCoreTests",
			dependencies: ["LibreScreenTimeCore"],
			path: "Tests/LibreScreenTimeCoreTests"
		),
	]
)
