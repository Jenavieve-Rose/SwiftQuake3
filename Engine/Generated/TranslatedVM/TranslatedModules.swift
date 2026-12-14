// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3VM

/// The game modules that were translated from the player's own files before the engine was built (D-16).
///
/// `Scripts/translate-qvms.sh` writes the modules beside this file, with an `Index.swift` that lists them. Git ignores
/// everything it writes. Without them the list is empty, and every module is interpreted.
///
/// ```swift
/// try VirtualMachine.load(.game, from: files, handler: handler, translations: TranslatedModules.all, print: print)
/// ```
public enum TranslatedModules: TranslatedModuleList {}
