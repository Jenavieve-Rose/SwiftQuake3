// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3BotLibrary
import Testing

/// Tests of what the bot library asks of the engine (`botlib_import_t`, `botlib.h`).
struct BotLibraryImportTests {
    @Test("Print kinds have id's PRT_ numbers")
    func printKindsMatchBotlibHeader() {
        #expect(BotPrintKind.allCases.map(\.rawValue) == [1, 2, 3, 4, 5])
    }
}
