// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3FileSystem
public import Quake3Foundation

extension VirtualMachine {
    /// Loads a game module from the game's files (`VM_Create`).
    ///
    /// ```swift
    /// let machine = try VirtualMachine.load(
    ///     .game, from: files, handler: handler, translations: TranslatedModules.all, print: { host.print($0) })
    /// ```
    ///
    /// - Parameters:
    ///   - module: Which module.
    ///   - files: The game's files. The module counts as used, which a pure server asks about.
    ///   - handler: What carries out the module's system calls.
    ///   - execution: How the module is to run.
    ///   - translations: The modules that were translated before the engine was built. One is used only if it was
    ///     made from the file that is loaded.
    ///   - print: Prints text on the console. It receives what id prints, and a line when there is no translation
    ///     for the file.
    /// - Returns: The machine, or `nil` when there is no such file.
    /// - Throws: `EngineError.fatal` when the file is not a valid program.
    public static func load(
        _ module: VMModule, from files: GameFileSystem, handler: any SystemCallHandler,
        execution: VMExecution = .translated, translations: [any TranslatedModule.Type] = [],
        print: (String) -> Void
    ) throws(EngineError) -> VirtualMachine? {
        print("Loading vm file \(module.path).\n")
        guard let contents = contents(of: module.path, in: files, print) else {
            print("Failed.\n")
            return nil
        }
        let program: QVMProgram
        do {
            program = try QVMProgram(contents: contents, file: module.path)
        } catch {
            throw .fatal(error.section == "header" ? "\(module.path) has bad header" : error.description)
        }
        let translation = execution == .interpreted ? nil : translations.first { $0.checksum == program.checksum }
        if translation == nil, execution != .interpreted, !translations.isEmpty {
            print("\(module.path) is not the file that was translated, so it is interpreted.\n")
        }
        return VirtualMachine(program: program, name: module.rawValue, handler: handler, translation: translation)
    }

    /// Returns a file's bytes.
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - files: The game's files.
    ///   - print: Prints text on the console, for an archive that is damaged.
    /// - Returns: The bytes, or `nil` when the file isn't there or can't be read.
    private static func contents(
        of path: String, in files: GameFileSystem, _ print: (String) -> Void
    ) -> [UInt8]? {
        do {
            return try files.contents(of: path)
        } catch {
            print("WARNING: \(error)\n")
            return nil
        }
    }
}
