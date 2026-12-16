// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Commands
public import Quake3Foundation
public import Quake3Server

/// What one piece of server work hands back to the host: its answer, and what it changed or asked for.
///
/// ``ServerHost`` makes one at the end of each of its methods. The console variables travel with the work: the host
/// passes the client's table in, the server changes it as id's shared `cvar_t` list would have been changed, and the
/// host puts the table back into the client. Only one actor holds the table at a time, so no change is lost and
/// none is seen half made.
///
/// ```swift
/// let turn = await server.runFrame(milliseconds: 16, variables: client.variables)
/// client.variables = turn.variables
/// client.print(turn.output)
/// ```
public struct ServerTurn<Answer: Sendable>: Sendable {
    /// The console variables as the server left them.
    public var variables: ConsoleVariables

    /// The text the server and its game printed, in order.
    public var output: String

    /// The command text the game module queued with `trap_SendConsoleCommand`, in order.
    public var commands: [ConsoleCommand]

    /// A Boolean value that indicates whether a level was running after the work (`com_sv_running`).
    public var isRunning: Bool

    /// The work's answer, or the error that stopped it.
    public var result: Result<Answer, EngineError>
}
