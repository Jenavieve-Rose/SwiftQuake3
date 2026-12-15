// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeGame {
    /// Sees whether the game type changed since the last level, so that saved sessions are ignored
    /// (`G_InitWorldSession`, `g_session.c`).
    mutating func initialiseWorldSession() {
        let savedGameType = QVMLibrary.integer(from: services.variableText("session"))
        if variable(.gameType).integer != savedGameType {
            level.isNewSession = true
            print("Gametype changed, clearing session data.\n")
        }
    }

    /// Saves the game type and every connected client's session in variables, for the next level
    /// (`G_WriteSessionData`, `g_session.c`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    func writeSessionData() throws(EngineError) {
        try services.setVariable("session", to: QVMFormat.format("%i", .integer(variable(.gameType).integer)))
        for number in 0..<min(max(level.maximumClients, 0), clients.count)
        where clients[number].persistent.connection == .connected {
            try writeSession(of: number)
        }
    }

    /// Saves a client's session in the variable `session` followed by its number
    /// (`G_WriteClientSessionData`, `g_session.c`).
    ///
    /// - Parameter number: The client's number.
    /// - Throws: `EngineError` when the variable can't be set.
    func writeSession(of number: Int) throws(EngineError) {
        let session = clients[number].session
        let text = QVMFormat.format(
            "%i %i %i %i %i %i %i", .integer(session.team), .integer(session.spectatorTime),
            .integer(session.spectatorState), .integer(session.spectatorClient), .integer(session.wins),
            .integer(session.losses), .integer(session.teamLeader))
        try services.setVariable(QVMFormat.format("session%i", .integer(Int32(number))), to: text)
    }
}
