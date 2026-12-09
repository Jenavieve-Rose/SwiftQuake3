// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The headless companion to the app: inspection, replay and capture for the parity checks.
/// Subcommands arrive with the phases that need them; today it only identifies the engine.
@main
enum Q3Tool {
    static func main() {
        print(EngineIdentity.banner)
    }
}
