// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Cases of the variables that the traces don't hold: handles, flags cleared by their readers, number text.
@Suite("Console variables")
struct ConsoleVariableTests {
    @Test("A handle reaches its variable until cvar_restart removes it")
    func handlesOutliveNames() throws {
        var variables = ConsoleVariables()
        let kept = try variables.register("kept", defaultValue: "1")
        let created = try variables.set("made", to: "2", by: .player)
        #expect(variables[kept]?.value == "1")
        #expect(variables[created]?.value == "2")
        variables.restart()
        #expect(variables[kept]?.value == "1")
        #expect(variables[created] == nil)
        #expect(variables["made"] == nil)
        #expect(variables[ConsoleVariableHandle(rawValue: 5000)] == nil)
        #expect(variables[ConsoleVariableHandle(rawValue: -1)] == nil)
    }

    @Test("Names that share id's hash are still found after a restart removes one of them")
    func restartKeepsOtherNames() throws {
        var variables = ConsoleVariables()
        // id's chain for one hash loses what follows a removed variable (cvar.c); the port has no chains.
        try variables.register("ab", defaultValue: "1")
        _ = try variables.set("user", to: "2", by: .player)
        variables.restart()
        #expect(variables["AB"]?.value == "1")
    }

    @Test("A change is seen once by whoever takes it")
    func takesModification() throws {
        var variables = ConsoleVariables()
        let handle = try variables.register("r_mode", defaultValue: "3")
        let first = [variables.takeModification(of: handle), variables.takeModification(of: handle)]
        #expect(first == [true, false])
        try variables.set("r_mode", to: "4")
        let second = variables.takeModification(of: handle)
        #expect(second)
    }

    @Test("A missing variable reads as nothing and zero")
    func readsMissingVariable() {
        let variables = ConsoleVariables()
        #expect(variables.string("nope").isEmpty)
        #expect(variables.number("nope") == 0)
        #expect(variables.integer("nope") == 0)
    }

    @Test(
        "A number becomes text as %i or %f writes it",
        arguments: [
            (3, "3"), (-2, "-2"), (0.1, "0.100000"), (-2.75, "-2.750000"), (1e-7, "0.000000"),
            (-1e-7, "-0.000000"), (3e9, "3000000000.000000"), (0.5, "0.500000"), (0.0000005, "0.000000"),
            (8_388_607.5, "8388607.500000"), (.infinity, "inf"), (-.infinity, "-inf"), (.nan, "nan"),
        ] as [(Float, String)]
    )
    func writesNumbers(number: Float, expected: String) {
        #expect(number.consoleText == expected)
    }

    @Test("Setting a variable to its value resets nothing and reports no change")
    func ignoresEqualValue() throws {
        var variables = ConsoleVariables()
        try variables.register("rate", defaultValue: "3000", flags: .userInfo)
        variables.modifiedFlags = []
        try variables.set("rate", to: "3000")
        #expect(variables.modifiedFlags.isEmpty)
        #expect(variables["rate"]?.modificationCount == 1)
    }

    @Test("The info string leaves out what doesn't fit and says so")
    func infoStringReportsOverflow() throws {
        var variables = ConsoleVariables()
        try variables.register("long", defaultValue: String(repeating: "x", count: 1100), flags: .serverInfo)
        try variables.register("map", defaultValue: "q3dm1", flags: .serverInfo)
        let info = variables.infoString(of: .serverInfo, size: .standard)
        let notices = variables.takeNotices()
        #expect(info.text == "\\map\\q3dm1")
        #expect(notices == [ConsoleNotice("Info string length exceeded\n")])
    }

    @Test("Two different defaults give a warning that only developers see")
    func warnsAboutDefaults() throws {
        var variables = ConsoleVariables()
        try variables.register("fov", defaultValue: "90")
        try variables.register("fov", defaultValue: "100")
        let notices = variables.takeNotices()
        #expect(
            notices == [
                ConsoleNotice(
                    "Warning: cvar \"fov\" given initial values: \"90\" and \"100\"\n", isForDevelopers: true)
            ])
    }
}
