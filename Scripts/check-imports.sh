#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Design doc audit S10: SwiftQuake3 uses Apple frameworks and the Swift standard library only.
# Fails when any Swift file imports a module that is neither on the allow-list below nor one of this
# project's own modules.
#
#   Scripts/check-imports.sh              check the package manifest, Engine sources, translated code and tests, App and AppTests
#   Scripts/check-imports.sh --self-test  prove the check catches a planted non-Apple import (test T0.5)
set -euo pipefail

root=${0:A:h:h}

apple_modules=(
    Swift Foundation Synchronization Observation Testing PackageDescription
    SwiftUI AppKit UniformTypeIdentifiers
    Metal MetalKit QuartzCore CoreGraphics ImageIO simd
    PHASE AVFAudio ModelIO
    Network GameController Compression CryptoKit OSLog os
)

# Every module name imported by the Swift files under the given directories, one per line.
imported_modules() {
    grep -rhE --include='*.swift' '^[[:space:]]*(@[A-Za-z_]+(\([^)]*\))?[[:space:]]+)*((public|package|internal|fileprivate|private)[[:space:]]+)?import[[:space:]]' "$@" \
        | sed -E 's/^.*import[[:space:]]+((struct|class|enum|protocol|func|var|let|typealias)[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*).*$/\3/' \
        | sort -u
}

# Prints each disallowed import and returns non-zero if there is one.
check() {
    local own_modules=("${(@f)$(ls "$root/Engine/Sources")}" TranslatedVM TranslatedTestPrograms Quake3TestSupport SwiftQuake3)
    local allowed=($apple_modules $own_modules)
    local failed=0
    for module in $(imported_modules "$@"); do
        if (( ! ${allowed[(Ie)$module]} )); then
            print -u2 "Disallowed import: $module (not an Apple framework or a SwiftQuake3 module)"
            failed=1
        fi
    done
    return $failed
}

if [[ ${1:-} == --self-test ]]; then
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    mkdir "$scratch/good" "$scratch/bad"
    print 'import Foundation\npublic import Metal\n@testable import Quake3Foundation' > "$scratch/good/Good.swift"
    print 'import Foundation\nimport SDL2' > "$scratch/bad/Bad.swift"
    check "$scratch/good" || { print -u2 "self-test: allowed imports were rejected"; exit 1 }
    if check "$scratch/bad" 2>/dev/null; then
        print -u2 "self-test: a planted non-Apple import was not caught"
        exit 1
    fi
    print "check-imports.sh: self-test passed."
    exit 0
fi

check "$root/Engine/Package.swift" "$root/Engine/Sources" "$root/Engine/Generated" "$root/Engine/Tests" "$root/App" "$root/AppTests"
print "check-imports.sh: every import is an Apple framework or a SwiftQuake3 module."
