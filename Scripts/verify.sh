#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The phase gate's one command (design doc 7.3): lint, check the Xcode project is current, check imports
# against the Apple-only allow-list, check that no target skips tests, translate the game's bytecode, build
# Debug and Release for arm64 from nothing with no warnings, then test the phase's work: the tests in the test
# files added or changed since the last `Phase N:` commit, once optimised with Metal validation and once under
# Thread Sanitizer, and the app's own tests. Any failure stops the script with a non-zero exit status.
#
#   Scripts/verify.sh               the phase's tests (owner's call, 17 Dec 2026: a gate checks its own phase)
#   Scripts/verify.sh --since REV   the tests changed since REV instead of the last phase commit
#   Scripts/verify.sh --all         every test, as before a release
#
# Retail-data tests run when SWIFTQUAKE3_DATA, or a Game3/baseq3 or "Game Files/baseq3" folder above
# the project, holds pak0.pk3 … pak8.pk3; otherwise they are skipped, which the summary reports.
set -euo pipefail

root=${0:A:h:h}
cd "$root"
build_root="$root/build/verify"
derived_data="$build_root/DerivedData"
destination='platform=macOS,arch=arm64'
# Always from nothing: an incremental build doesn't repeat the warnings of files it doesn't compile again.
rm -rf "$build_root"
mkdir -p "$build_root"

scope=phase
since=$(git log -1 --format=%H --extended-regexp --grep='^Phase [0-9]+: ')
while (( $# )); do
    case $1 in
        --all) scope=all ;;
        --since) since=$(git rev-parse --verify "$2^{commit}"); shift ;;
        *) print "verify.sh: unknown option $1" >&2; exit 2 ;;
    esac
    shift
done

step() { print -P "\n%B==> $1%b" }

# Runs a build and fails if it prints a warning. Some Swift diagnostics stay warnings even when the
# package treats all of them as errors.
build() {
    "$@" 2>&1 | tee "$build_root/build.log"
    # One line is not ours: SwiftPM's build system prints "missing creator for mutated node" for the
    # Contents/MacOS folder of a resource bundle with a compiled .metal file, in debug builds only
    # (Swift 6.4.3; a probe package with one .metal file shows it too). It is ignored for the renderer's
    # bundle alone, so every other warning still fails the build.
    if grep 'warning: ' "$build_root/build.log" \
        | grep -qv 'missing creator for mutated node: .*_Quake3MetalRenderer\.bundle/Contents/MacOS'; then
        print "The build has warnings." >&2
        exit 1
    fi
}

step "Lint (swift-format --strict)"
swift format lint --strict --recursive Engine/Package.swift Engine/Sources Engine/Tests App AppTests \
    Engine/Generated/TranslatedVM/TranslatedModules.swift \
    Engine/Generated/TranslatedTestPrograms/TranslatedTestPrograms.swift

step "Imports are Apple frameworks only"
Scripts/check-imports.sh --self-test
Scripts/check-imports.sh

step "No target skips tests"
Scripts/check-test-targets.sh

step "Xcode project matches project.yml"
# XcodeGen writes paths relative to the project, so regenerate in place against a saved copy.
committed="$build_root/committed-project"
rm -rf "$committed" && cp -R SwiftQuake3.xcodeproj "$committed"
xcodegen generate --quiet --spec project.yml
if ! diff -r -q "$committed" SwiftQuake3.xcodeproj -x xcuserdata -x project.xcworkspace; then
    rm -rf SwiftQuake3.xcodeproj && mv "$committed" SwiftQuake3.xcodeproj
    print "SwiftQuake3.xcodeproj is stale: run 'xcodegen generate' and commit the result." >&2
    exit 1
fi

step "Bytecode translated to Swift"
# Design doc D-16. Every later build and test has the modules and the tests' own programs in it.
Scripts/translate-test-programs.sh
Scripts/translate-qvms.sh --clean
if Scripts/translate-qvms.sh --print-folder; then
    Scripts/translate-qvms.sh --base-only
else
    print "The retail modules stay untranslated, and the tests of their translations are skipped."
fi
if [[ -n $(git ls-files Engine/Generated | grep -vE '/Translated(Modules|TestPrograms)\.swift$') ]]; then
    print "Translated bytecode must not be committed (design doc, audit A5.4)." >&2
    exit 1
fi

# The tests to run: in phase mode, the suites declared or extended in the test files added or changed since
# `since` (committed, staged, unstaged or new). Swift Testing names a test `Module.Suite/test()`.
filter=()
if [[ $scope == phase ]]; then
    suites=(${(f)"$( { git diff --name-only "$since" -- Engine/Tests; git ls-files --others --exclude-standard Engine/Tests; } \
        | grep '\.swift$' | sort -u | while read -r file; do
            [[ -f $file ]] && grep -qE '@(Test|Suite)' "$file" \
                && grep -hoE '^[[:space:]]*(@Suite[^)]*\)[[:space:]]*)?(struct|extension|final class|enum) [A-Za-z0-9_]+' "$file" \
                | awk '{print $NF}'
        done | sort -u )"})
    if (( ${#suites} == 0 )); then
        print "No test file changed since ${since[1,9]}: only the checks and builds run."
    else
        filter=(--filter "\\.(${(j:|:)suites})/")
        print "Phase tests since ${since[1,9]}: ${(j:, :)suites}"
    fi
fi

step "Engine package build and tests (debug, arm64)"
build swift build --package-path Engine --arch arm64 --build-tests --scratch-path "$build_root/swiftpm-debug"

step "Engine package build and tests (release, arm64)"
# -enable-testing lets the optimised tests reach internal declarations; the same build gives q3tool.
build swift build --package-path Engine --configuration release --arch arm64 -Xswiftc -enable-testing --build-tests \
    --scratch-path "$build_root/swiftpm-release"

step "q3tool runs"
tool_directory=$(swift build --package-path Engine --configuration release --arch arm64 -Xswiftc -enable-testing \
    --scratch-path "$build_root/swiftpm-release" --show-bin-path)
tool_banner=$("$tool_directory/q3tool")
print "$tool_banner"
[[ $tool_banner == "SwiftQuake3 (behaviour target Q3 1.32b, protocol 68)" ]]

if [[ -f Engine/Generated/TranslatedVM/Index.swift ]]; then
    step "Translated modules are faster than the interpreter"
    # Test T5.9. The tool prints how many times as fast each module is.
    profile=$("$tool_directory/q3tool" vm profile --data "$(Scripts/translate-qvms.sh --print-folder)" qagame cgame ui)
    print "$profile" | grep -E '^[a-z]|total|interpreted|translated'
    [[ $(print "$profile" | grep -cE 'ms, [0-9.]+ times as fast') == 3 ]]
    if print "$profile" | grep -qE 'ms, 0(\.[0-9]+)? times as fast'; then
        print "A translated module is slower than the interpreter." >&2
        exit 1
    fi
fi

configurations=(Debug)
[[ $scope == all ]] && configurations+=(Release)
for configuration in $configurations; do
    step "App build ($configuration, arm64)"
    build xcodebuild -quiet -project SwiftQuake3.xcodeproj -scheme SwiftQuake3 -configuration "$configuration" \
        -destination "$destination" -derivedDataPath "$derived_data" build
done

package_log="$build_root/package-tests.log"
if [[ $scope == all || ${#filter} -gt 0 ]]; then
    step "Engine package tests, optimised, with Metal API and shader validation"
    # metal.md and audit A9.4: the renderer's tests must be clean under both validation layers. Optimised, the
    # retail tests compare every asset, map and bot map, where a debug build compares a sample (T3.8, T4.3,
    # T14.2 to T14.5).
    MTL_DEBUG_LAYER=1 MTL_SHADER_VALIDATION=1 swift test --package-path Engine --configuration release --arch arm64 \
        -Xswiftc -enable-testing --scratch-path "$build_root/swiftpm-release" --skip-build $filter 2>&1 | tee "$package_log"

    step "Engine package tests under Thread Sanitizer, optimised"
    # Design doc 5.5 and D-11: every phase gate runs its tests once with data-race detection.
    swift test --package-path Engine --configuration release --arch arm64 -Xswiftc -enable-testing \
        --scratch-path "$build_root/swiftpm-thread-sanitizer" --sanitize=thread $filter
fi

step "App tests"
rm -rf "$build_root/app-tests.xcresult"
xcodebuild -quiet -project SwiftQuake3.xcodeproj -scheme SwiftQuake3 -destination "$destination" \
    -derivedDataPath "$derived_data" -resultBundlePath "$build_root/app-tests.xcresult" \
    -only-testing:SwiftQuake3Tests test

step "Summary"
if [[ -f $package_log ]]; then
    grep -E 'Test run with' "$package_log" || true
    grep -E '^Retail load' "$package_log" || true
    print "Skipped package tests: $(grep -c ' skipped' "$package_log" || true)"
fi
print "verify.sh ($scope): all steps passed."
