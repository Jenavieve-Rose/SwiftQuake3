// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The headless companion to the app, for inspection, replay and capture in the parity checks.
///
/// Subcommands arrive with the phases that need them. Today it only identifies the engine, and
/// `Scripts/verify.sh` checks the line it prints.
@main
enum Q3Tool {
    /// Prints the engine's banner to standard output.
    static func main() {
        print(EngineIdentity.banner)
    }
}
