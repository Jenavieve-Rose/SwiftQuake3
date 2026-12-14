#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Translates the made-up programs of the virtual machine's tests to Swift, so that test T5.8 can compare them with
# the interpreter. The result goes into Engine/Generated/TranslatedTestPrograms, which git ignores. No game files
# are needed. Without it, the test is skipped.
#
#   Scripts/translate-test-programs.sh           translates the programs
#   Scripts/translate-test-programs.sh --clean   only removes what an earlier run made
set -euo pipefail

root=${0:A:h:h}
output="$root/Engine/Generated/TranslatedTestPrograms"
rm -f "$output"/QVM_*.swift(N) "$output/Index.swift"
[[ ${1:-} == --clean ]] && exit 0

swift build --package-path "$root/Engine" --product q3tool --quiet
"$(swift build --package-path "$root/Engine" --show-bin-path)/q3tool" vm translate \
    --list TranslatedTestPrograms --output "$output" \
    "$root"/Engine/Tests/Quake3VMTests/Fixtures/{operations,sequences,faults}.qvm
