#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# The comparison harness's one command (design doc 7.2): builds the ioquake3 reference from
# ioq3-main for arm64, prints its version, runs its capture commands and checks that it still
# reproduces every pinned fixture in Reference/Fixtures byte for byte.
#
# Needs cmake, an installed SDL2 (the reference client links it) and the retail data
# (SWIFTQUAKE3_DATA or Game3/baseq3): the reference cannot start without pak0.pk3 … pak8.pk3.
#
#   Scripts/parity.sh             build and check
#   Scripts/parity.sh --no-build  check with the binaries already built
#   Scripts/parity.sh --pin       re-pin the fixtures from this run (review the diff first)
#
# Later phases add their Swift-against-reference comparisons below the reproduce step.
set -euo pipefail
root=${0:A:h:h}
python3 "$root/Reference/reproduce.py" "$@"
