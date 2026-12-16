// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// The headless companion to the app, for inspection, replay and capture in the parity checks.
///
/// Subcommands arrive with the phases that need them. Without one it identifies the engine, and
/// `Scripts/verify.sh` checks the line it prints.
///
/// ```
/// q3tool vm info ui.qvm
/// q3tool listen --data ../Game3 four
/// ```
@main
enum Q3Tool {
    /// Runs the subcommand, and prints an error to standard error with exit status 1 if it fails.
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            print(EngineIdentity.banner)
            return
        }
        do {
            switch command {
            case "vm": try VMTool(arguments: Array(arguments.dropFirst())).run()
            case "listen": try ListenTool(arguments: Array(arguments.dropFirst())).run()
            default: throw ToolError("unknown command \(command)\n\(VMTool.usage)\n\(ListenTool.usage)")
            }
        } catch {
            FileHandle.standardError.write(Data("q3tool: \(error)\n".utf8))
            exit(1)
        }
    }
}

/// A reason why the tool can't do what it was asked, for the person who asked.
struct ToolError: Error, CustomStringConvertible {
    /// The reason.
    let description: String

    /// Creates an error.
    ///
    /// - Parameter description: The reason.
    init(_ description: String) { self.description = description }
}
