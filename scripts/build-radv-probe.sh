#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later

# Build the small app-process RADV loader probe. It does not build the iDroid APK or
# RADV itself. Build the pinned libadrenotools shim first (scripts/build-gpu.sh shim).
set -euo pipefail
. "$(dirname "$0")/../gpu/env.sh"

A=$GPU_OUT/adrenotools
OUT=$GPU_OUT/radv-probe
for f in "$A/libadrenotools.a" "$A/lib/linkernsbypass/liblinkernsbypass.a"; do
    [ -f "$f" ] || {
        echo "build-radv-probe.sh: missing $f; run scripts/gpu-sources.sh libadrenotools and scripts/build-gpu.sh shim" >&2
        exit 1
    }
done

mkdir -p "$OUT"
"$CXX_aarch64_linux_android" -std=c++20 -O2 -Wall -Wextra -Werror \
    -I "$GPU_SRC/libadrenotools/include" \
    "$REPO/gpu/tests/radv-probe.cpp" \
    "$A/libadrenotools.a" "$A/lib/linkernsbypass/liblinkernsbypass.a" \
    -landroid -ldl -llog -static-libstdc++ -o "$OUT/radv-probe"
"$NDK_BIN/llvm-strip" -o "$OUT/radv-probe.stripped" "$OUT/radv-probe"
mv "$OUT/radv-probe.stripped" "$OUT/radv-probe"
echo "built $OUT/radv-probe (arm64 Android executable; run inside the target app UID)"
