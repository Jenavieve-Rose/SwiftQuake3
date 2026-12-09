#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Design doc audit A0.2: no target skips tests.
#
#   1. Every engine module that holds Swift code has a test target, Engine/Tests/<Module>Tests.
#      A module that is still a placeholder (comments only) needs none. The q3tool executable is
#      exercised by verify.sh, which runs it.
#   2. Every folder of tests is a declared package target, so `swift test` runs it.
#   3. Every package test target is in the SwiftQuake3 scheme (project.yml), so Xcode and
#      `xcodebuild test` run the same tests as `swift test`.
set -euo pipefail

root=${0:A:h:h}
failed=0

for module_directory in "$root"/Engine/Sources/*(/); do
    module=${module_directory:t}
    [[ $module == q3tool ]] && continue
    # Any line that is neither blank nor a comment counts as code.
    if grep -rqvE --include='*.swift' '^[[:space:]]*(//.*)?$' "$module_directory" \
        && [[ ! -d "$root/Engine/Tests/${module}Tests" ]]; then
        print -u2 "No tests: $module has code, but Engine/Tests/${module}Tests does not exist."
        failed=1
    fi
done

package_description=$(swift package --package-path "$root/Engine" describe --type json)
for test_directory in "$root"/Engine/Tests/*Tests(/); do
    test_target=${test_directory:t}
    if [[ $package_description != *"\"name\" : \"$test_target\""* ]]; then
        print -u2 "Not a package target: $test_target is a folder of tests that Package.swift does not declare."
        failed=1
    fi
    if ! grep -q "package: SwiftQuake3Engine/$test_target\$" "$root/project.yml"; then
        print -u2 "Not in the scheme: add 'package: SwiftQuake3Engine/$test_target' to the test targets in project.yml."
        failed=1
    fi
done

(( failed )) && exit 1
print "check-test-targets.sh: every module with code has tests, and the scheme runs every test target."
