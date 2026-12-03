#!/bin/bash
# Downloads the official NVIDIA 580 driver, renames its kernel modules and builds them. No root, installs nothing.
# Usage: build.sh [kernel version]   (default: running kernel)
set -euo pipefail
V=580.178.04; SHA=5975a86ee45bffcb626f51ae33d1169b108186a2ea47ad651e72f13fa4b6d6f9
B=$(dirname "$(readlink -f "$0")"); K=${1:-$(uname -r)}; F=NVIDIA-Linux-x86_64-$V.run; W=$B/work
[ -d "/lib/modules/$K/build" ] || { echo "kernel headers missing for $K" >&2; exit 1; }
mkdir -p "$W"; cd "$W"
[ -f "$F" ] || { curl -fL -o "$F.part" "https://us.download.nvidia.com/XFree86/Linux-x86_64/$V/$F"; mv "$F.part" "$F"; }
echo "$SHA  $F" | sha256sum -c -
[ -d "$V" ] || { rm -rf "$V.tmp"; sh "$F" --extract-only --target "$W/$V.tmp" > /dev/null; mv "$V.tmp" "$V"; }
rm -rf "build-$K"; "$B/rename-p40.sh" "$V/kernel" "build-$K"
S=/lib/modules/$K/source; [ -d "$S" ] || S=/lib/modules/$K/build
echo "building for $K (log: $W/build-$K.log)"
make -C "build-$K" -j"$(nproc)" NV_KERNEL_MODULES="nvidia nvidia-uvm" SYSSRC="$S" SYSOUT="/lib/modules/$K/build" modules > "build-$K.log" 2>&1 \
  || { tail -30 "build-$K.log"; exit 1; }
mkdir -p "$B/modules/$K" "$B/userspace"
cp "build-$K"/{nvidia_p40,nvidia-p40-uvm}.ko "$B/modules/$K/"
# Matching 580 userspace, kept out of the system paths
for l in libcuda libnvidia-ml libnvidia-ptxjitcompiler libnvidia-cfg; do cp "$V/$l.so.$V" "$B/userspace/"; ln -sfn "$l.so.$V" "$B/userspace/$l.so.1"; done
cp "$V/libnvidia-nvvm.so.$V" "$B/userspace/"; ln -sfn "libnvidia-nvvm.so.$V" "$B/userspace/libnvidia-nvvm.so.4"
cp "$V/nvidia-smi" "$B/userspace/"; cp "$V/LICENSE" "$B/userspace/NVIDIA-LICENSE"
echo "OK: $B/modules/$K"
