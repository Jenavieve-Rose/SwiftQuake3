// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3VM

/// The made-up programs of `Reference/virtualmachine.py`, translated so that tests can compare them (T5.8).
///
/// `Scripts/translate-test-programs.sh` writes them beside this file. Git ignores everything it writes. Without them
/// the list is empty, and the tests that need it are skipped.
///
/// ```swift
/// let translation = TranslatedTestPrograms.all.first { $0.checksum == program.checksum }
/// ```
public enum TranslatedTestPrograms: TranslatedModuleList {}
