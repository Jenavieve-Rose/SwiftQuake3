// SPDX-License-Identifier: GPL-2.0-or-later

extension String {
    /// The whole number at the start of the text, read as the bytecode's `atoi` reads it (`bg_lib.c`).
    ///
    /// ```swift
    /// " -12x".bytecodeInteger  // -12
    /// ```
    var bytecodeInteger: Int32 { QVMLibrary.integer(from: self) }

    /// The number at the start of the text, read as the bytecode's `atof` reads it (`bg_lib.c`).
    ///
    /// ```swift
    /// "0.1".bytecodeFloat  // 0.1 summed in single precision
    /// ```
    var bytecodeFloat: Float { QVMLibrary.float(from: self) }
}
