#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The comparison harness's one command (design doc 7.2): builds id's own C files with a capture
# program, and the ioquake3 reference from ioq3-main, both for arm64. Runs their captures and checks
# that they still reproduce every pinned fixture byte for byte.
#
# The ioquake3 half needs cmake, an installed SDL2 (the reference client links it) and the retail data
# (SWIFTQUAKE3_DATA or Game3/baseq3): the reference cannot start without pak0.pk3 … pak8.pk3.
#
#   Scripts/parity.sh             build and check
#   Scripts/parity.sh --no-build  check with the binaries already built
#   Scripts/parity.sh --id-only   only the captures from id's C files, which need none of that
#   Scripts/parity.sh --pin       re-pin the fixtures from this run (review the diff first)
#
# Later phases add their Swift-against-reference comparisons below the reproduce step.
set -euo pipefail
root=${0:A:h:h}
python3 "$root/Reference/reproduce.py" "$@"

# T14.7: the bot calls and the structure layouts the server bridge reads, taken from id's headers. With --pin
# they are written again; otherwise they must match their fixtures.
if (( ${@[(Ie)--pin]} )); then
    python3 "$root/Reference/botcalls.py"
    python3 "$root/Reference/botlayouts.py"
else
    python3 "$root/Reference/botcalls.py" --check
    python3 "$root/Reference/botlayouts.py" --check
fi
