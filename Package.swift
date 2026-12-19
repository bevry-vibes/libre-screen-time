// swift-tools-version: 6.4
import PackageDescription

let package = Package(
	name: "OpenScreenTime",
	platforms: [.macOS(.v27), .iOS(.v27)],
	products: [
		.library(name: "OpenScreenTimeCore", targets: ["OpenScreenTimeCore"]),
		.executable(name: "open-screentime", targets: ["OpenScreenTimeCLI"]),
	],
	targets: [
		.target(
			name: "OpenScreenTimeCore",
			path: "Sources/OpenScreenTimeCore",
			linkerSettings: [
				.linkedFramework("Network"),
			]
		),
		.executableTarget(
			name: "OpenScreenTimeCLI",
			dependencies: ["OpenScreenTimeCore"],
			path: "Sources/OpenScreenTimeCLI"
		),
		.testTarget(
			name: "OpenScreenTimeCoreTests",
			dependencies: ["OpenScreenTimeCore"],
			path: "Tests/OpenScreenTimeCoreTests"
		),
	]
)
