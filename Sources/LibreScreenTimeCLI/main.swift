import Foundation
import LibreScreenTimeCore

let exitCode = await CLI.run(arguments: Array(CommandLine.arguments.dropFirst()))
exit(Int32(exitCode))
