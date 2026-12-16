// SPDX-License-Identifier: GPL-2.0-or-later

/// A game module that runs as bytecode, with its own memory (`vm_t`, `vm.c` and `vm_interpreted.c`).
///
/// Make one with ``init(program:name:handler:translation:)``, or from the game's files with
/// ``load(_:from:handler:execution:translations:print:)``. The engine calls the module with
/// ``call(_:arguments:)``, whose first number says what it wants. The module calls the engine back through its
/// ``SystemCallHandler``, and the handler may call the module again.
///
/// The machine runs in one of two ways with the same results. The interpreter executes ``program`` itself. A
/// ``TranslatedModule`` is the same bytecode turned into Swift and compiled with the engine, which is faster.
/// Whatever the bytecode does, only ``memory`` changes, and a fault ends the call with a ``VMError``.
///
/// ```swift
/// var machine = VirtualMachine(program: program, name: "ui", handler: handler)
/// let version = try machine.call(0)
/// ```
public struct VirtualMachine: ~Copyable {
    /// The size of the program stack, the last part of the memory, in bytes (`STACK_SIZE`).
    public static let stackSize = 0x20000

    /// The size of the frame that a call from the engine makes: a return address, a spare word and ten arguments.
    static let callFrameSize: Int32 = 48

    /// The most numbers a call can pass, the command among them.
    public static let argumentLimit = 10

    /// The most calls that can wait for each other: a module calls its host, which calls the module, and so on.
    ///
    /// id's engine has no limit, and would run out of its own stack. Each call takes up to 34 KB of the thread's stack
    /// in a build without optimisation, and the engine's threads have 512 KB.
    public static let callLimit = 8

    /// The module's name, such as `qagame`, for messages.
    public let name: String

    /// The bytecode.
    public let program: QVMProgram

    /// The module's memory.
    public var memory: VMMemory

    /// What carries out the module's system calls.
    let handler: any SystemCallHandler

    /// The module as Swift, or `nil` to interpret it.
    let translation: (any TranslatedModule.Type)?

    /// The address of the running frame, or the memory's size when nothing runs.
    ///
    /// Frames grow downwards.
    var programStack: Int32

    /// The number of translated procedures that are running, one inside the other.
    var nesting: Int32 = 0

    /// The number of calls from the engine that haven't returned.
    private var callCount = 0

    /// The lowest address that the program stack must stay above.
    @usableFromInline
    let stackBottom: Int32

    /// How many instructions the module may still run before a call fails, or `nil` for no limit.
    ///
    /// It is for tests, so that a program that never ends fails instead, and so that a module can be made to fault
    /// mid-game (T13.6). The module is interpreted while it is set, and slower. When it runs out the call faults
    /// with `budgetExhausted` and the limit is taken away, as a real fault happens once: the engine's recovery
    /// can still shut the module down.
    public var instructionBudget: Int?

    /// How often each instruction ran since ``startProfiling()``, or `nil` when nothing is counted.
    var instructionCounts: [Int]?

    /// Creates a machine with a program's initial memory.
    ///
    /// - Parameters:
    ///   - program: The bytecode.
    ///   - name: The module's name, for messages.
    ///   - handler: What carries out the module's system calls.
    ///   - translation: The module as Swift. It is used only if it was made from this very program. Leave it out to
    ///     interpret.
    public init(
        program: QVMProgram, name: String, handler: any SystemCallHandler,
        translation: (any TranslatedModule.Type)? = nil
    ) {
        self.name = name
        self.program = program
        self.handler = handler
        self.translation = translation?.checksum == program.checksum ? translation : nil
        memory = VMMemory(of: program)
        programStack = Int32(program.memorySize)
        stackBottom = Int32(max(program.memorySize - Self.stackSize, 0))
    }

    /// A Boolean value that indicates whether the module runs as Swift, not in the interpreter.
    public var isTranslated: Bool { translation != nil }

    /// Calls the module (`VM_Call`).
    ///
    /// The numbers become the arguments of the module's `vmMain`. A handler may call this while the module waits for
    /// a system call: the new call uses the stack below the waiting one.
    ///
    /// ```swift
    /// try machine.call(8, arguments: [levelTime])  // GAME_RUN_FRAME
    /// ```
    ///
    /// - Parameters:
    ///   - command: What the module is to do, such as `GAME_INIT`.
    ///   - arguments: Up to nine more numbers. The rest are zero.
    /// - Returns: The module's answer.
    /// - Throws: ``VMError`` when the bytecode did something impossible or the host stopped it. The machine can be
    ///   called again, and its memory is as the call left it.
    @discardableResult
    public mutating func call(_ command: Int32, arguments: [Int32] = []) throws(VMError) -> Int32 {
        callCount += 1
        defer { callCount -= 1 }
        guard callCount <= Self.callLimit else { throw fault(.nestedTooDeep, at: 0) }
        let frame = programStack &- Self.callFrameSize
        guard frame > stackBottom else { throw fault(.programStackOverflow, at: 0) }
        memory.writeInt32(-1, at: frame)
        memory.writeInt32(0, at: frame + 4)
        memory.writeInt32(command, at: frame + 8)
        for index in 1..<Int32(Self.argumentLimit) {
            memory.writeInt32(index <= arguments.count ? arguments[Int(index) - 1] : 0, at: frame + 8 + 4 * index)
        }
        let call = TranslatedCall(programStack: frame, returnAddress: -1, operandDepth: 0, nesting: nesting)
        if let translation, instructionBudget == nil, instructionCounts == nil {
            return try translation.call(0, in: &self, call, site: 0)
        }
        return try interpret(0, call)
    }

    /// Puts the memory back as it was before the first call (`VM_Restart`).
    ///
    /// The server does this for `map_restart`, so that the module starts again without being loaded again.
    ///
    /// ```swift
    /// machine.restart()
    /// ```
    public mutating func restart() {
        memory.reset(to: program)
    }

    /// Returns an error of this module.
    ///
    /// - Parameters:
    ///   - reason: What went wrong.
    ///   - programCounter: The number of the instruction that was running.
    /// - Returns: The error, ready to throw.
    public func fault(_ reason: VMError.Reason, at programCounter: Int32) -> VMError {
        VMError(module: name, programCounter: Int(programCounter), reason: reason)
    }

    /// Carries out a system call, for the interpreter and for translated modules (`OP_CALL`).
    ///
    /// The number goes into the spare word of the caller's frame, right in front of the arguments, as in id's.
    ///
    /// - Parameters:
    ///   - target: What the program called: the number inverted, so that it is negative.
    ///   - programStack: The address of the caller's frame.
    ///   - site: The number of the calling instruction.
    ///   - nesting: The number of translated procedures that are running.
    /// - Returns: The host's answer.
    /// - Throws: ``VMError`` with the handler's reason.
    public mutating func systemCall(
        _ target: Int32, programStack: Int32, site: Int32, nesting: Int32
    ) throws(VMError) -> Int32 {
        let outer = (self.programStack, self.nesting)
        defer { (self.programStack, self.nesting) = outer }
        self.programStack = programStack &- 4
        self.nesting = nesting
        memory.writeInt32(~target, at: programStack &+ 4)
        let arguments = SystemCallArguments(frame: programStack &+ 8)
        do {
            return try handler.perform(~target, arguments, in: &self)
        } catch {
            throw fault(error, at: site)
        }
    }
}
