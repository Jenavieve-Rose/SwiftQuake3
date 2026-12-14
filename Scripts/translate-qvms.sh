#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Translates the player's own game modules from bytecode to Swift, before the engine is built (design doc D-16).
# The result goes into Engine/Generated/TranslatedVM, which git ignores: it is made from the game's files, so never
# commit or share it. Without it the engine interprets the modules, with the same results but slower.
#
#   Scripts/translate-qvms.sh [folder]         the folder that holds baseq3; found as the tests find it if left out
#   Scripts/translate-qvms.sh --team-arena …   Team Arena's modules as well
#   Scripts/translate-qvms.sh --clean          only removes what an earlier run made
#   Scripts/translate-qvms.sh --print-folder   only prints the folder that holds baseq3
#
# An optimised build takes some minutes longer with the modules in it.
set -euo pipefail

root=${0:A:h:h}
output="$root/Engine/Generated/TranslatedVM"
programs=(qagame cgame ui)
data=""
clean_only=0
print_only=0
for argument in "$@"; do
    case $argument in
        --team-arena) programs+=(missionpack/qagame missionpack/cgame missionpack/ui) ;;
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

# First, because the tool is built together with whatever is there.
rm -f "$output"/QVM_*.swift(N) "$output/Index.swift"
swift build --package-path "$root/Engine" --product q3tool --quiet
"$(swift build --package-path "$root/Engine" --show-bin-path)/q3tool" vm translate \
    --data "$data" --list TranslatedModules --output "$output" $programs
