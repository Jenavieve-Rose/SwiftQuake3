#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Translates the player's own game modules from bytecode to Swift, before the engine is built (design doc D-16).
# The result goes into Engine/Generated/TranslatedVM, which git ignores: it is made from the game's files, so never
# commit or share it. Without it the engine interprets the modules, with the same results but slower.
#
#   Scripts/translate-qvms.sh [folder]         the folder that holds baseq3; found as the tests find it if left out
#   Scripts/translate-qvms.sh --base-only …    only baseq3's modules (verify.sh, which tests only those)
#   Scripts/translate-qvms.sh --clean          only removes what an earlier run made
#   Scripts/translate-qvms.sh --print-folder   only prints the folder that holds baseq3
#
# Besides baseq3's it translates every other game folder's modules: Team Arena's and any mod's whose archives or
# folder hold bytecode (owner's call, 17 December 2026: a mod runs as Swift too). A mod without a module of its
# own uses baseq3's, which the tool translates only once. An optimised build takes some minutes longer with the
# modules in it.
set -euo pipefail

root=${0:A:h:h}
output="$root/Engine/Generated/TranslatedVM"
programs=(qagame cgame ui)
data=""
clean_only=0
print_only=0
base_only=0
for argument in "$@"; do
    case $argument in
        --base-only) base_only=1 ;;
        --clean) clean_only=1 ;;
        --print-folder) print_only=1 ;;
        -*) print -u2 "translate-qvms.sh: unknown option $argument"; exit 1 ;;
        *) data=$argument ;;
    esac
done

if (( clean_only )); then
    rm -f "$output"/QVM_*.swift(N) "$output/Index.swift"
    exit 0
fi

if [[ -z $data && -n ${SWIFTQUAKE3_DATA:-} ]]; then
    data=$SWIFTQUAKE3_DATA
    [[ ${data:A:t} == baseq3 ]] && data=${data:A:h}
fi
folder=$root
while [[ -z $data && $folder != / ]]; do
    for name in Game3 "Game Files"; do
        [[ -f "$folder/$name/baseq3/pak0.pk3" ]] && { data="$folder/$name"; break }
    done
    folder=${folder:h}
done
if [[ ! -d $data/baseq3 ]]; then
    print -u2 "translate-qvms.sh: no game files found. Give the folder that holds baseq3."
    exit 1
fi

if (( print_only )); then
    print "$data"
    exit 0
fi

# Every other game folder with bytecode in a PK3 or loose, in name order.
if (( ! base_only )); then
    for game in "$data"/*(N/on); do
        name=${game:t}
        [[ $name == baseq3 ]] && continue
        has_bytecode=0
        loose=("$game"/vm/*.qvm(N))
        (( $#loose )) && has_bytecode=1
        for archive in "$game"/*.pk3(N); do
            zipinfo -1 "$archive" 2>/dev/null | grep -qi '^vm/.*\.qvm$' && { has_bytecode=1; break }
        done
        (( has_bytecode )) && programs+=("$name/qagame" "$name/cgame" "$name/ui")
    done
fi

# First, because the tool is built together with whatever is there.
rm -f "$output"/QVM_*.swift(N) "$output/Index.swift"
swift build --package-path "$root/Engine" --product q3tool --quiet
"$(swift build --package-path "$root/Engine" --show-bin-path)/q3tool" vm translate \
    --data "$data" --list TranslatedModules --output "$output" $programs
