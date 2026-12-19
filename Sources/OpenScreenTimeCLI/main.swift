import Foundation
import OpenScreenTimeCore

let exitCode = await CLI.run(arguments: Array(CommandLine.arguments.dropFirst()))
exit(Int32(exitCode))
