#!/bin/bash
# Renames the proprietary NVIDIA 580 kernel module sources to nvidia_p40 / nvidia-p40-uvm (Tesla P40 only).
# Usage: rename-p40.sh <pristine 580 'kernel' dir> <new output dir>. Installs and loads nothing.
# Do not redistribute the output: the NVIDIA license forbids distributing modified headers and binaries.
set -euo pipefail
src=$(readlink -f "$1"); dst=$2
[ -e "$dst" ] && { echo "output already exists: $dst" >&2; exit 1; }
mkdir -p "$dst"
(cd "$src" && tar cf - --exclude='*.o' --exclude='*.ko' --exclude='*.cmd' --exclude='*.mod' --exclude='*.mod.c' \
   --exclude=conftest --exclude=Module.symvers --exclude=modules.order --exclude=nvidia-drm \
   --exclude=nvidia-modeset --exclude=nvidia-peermem --exclude=nv_compiler.h .) | tar xf - -C "$dst"
cd "$dst"
# Mandatory substitution: fails if the pattern is gone (different driver version).
sub() { local f=$1 from=$2 to=$3; grep -qE -- "$from" "$f" || { echo "pattern not found in $f: $from" >&2; exit 1; }; sed -i -E "s@$from@$to@g" "$f"; }

# 1. Module names
sub nvidia/nvidia.Kbuild '^obj-m \+= nvidia\.o' 'obj-m += nvidia_p40.o'
sub nvidia/nvidia.Kbuild '^nvidia-y' 'nvidia_p40-y'
sub nvidia-uvm/nvidia-uvm.Kbuild '^obj-m \+= nvidia-uvm\.o' 'obj-m += nvidia-p40-uvm.o'
sub nvidia-uvm/nvidia-uvm.Kbuild '^nvidia-uvm-y' 'nvidia-p40-uvm-y'
# 2. PCI driver name, /proc/driver/nvidia_p40, slab caches
sub common/inc/nv-linux.h '(define MODULE_BASE_NAME) "nvidia"' '\1 "nvidia_p40"'
# 3. Character devices (major 196 instead of 195)
sub common/inc/nv-chardev-numbers.h '(NV_MAJOR_DEVICE_NUMBER +)195' '\1196'
sub nvidia/nv.c '_cdev, "nvidia", ' '_cdev, "nvidia_p40", '
sub nvidia/nv.c '_cdev, "nvidiactl", ' '_cdev, "nvidia_p40ctl", '
# 4. Capabilities, NVLink, NVSwitch, platform driver
sub nvidia/nv-caps.c '"driver/nvidia-caps"' '"driver/nvidia-p40-caps"'
sub nvidia/nv-caps.c '"nvidia-caps"' '"nvidia-p40-caps"'
sub nvidia/nv-caps.c '"/driver/nvidia/' '"/driver/nvidia_p40/'
sub nvidia/nv-caps.c '"/driver/nvidia-nvlink/' '"/driver/nvidia-p40-nvlink/'
sub nvidia/nv-caps-imex.c '"nvidia-caps-imex-channels"' '"nvidia-p40-caps-imex"'
sub nvidia/nvlink_linux.c '"driver/nvidia-nvlink"' '"driver/nvidia-p40-nvlink"'
sub nvidia/nvlink_linux.h '"nvidia-nvlink"' '"nvidia-p40-nvlink"'
sub nvidia/procfs_nvswitch.c '"driver/nvidia-nvswitch"' '"driver/nvidia-p40-nvswitch"'
sub nvidia/export_nvswitch.h '"nvidia-nvswitch"' '"nvidia-p40-nvswitch"'
sub nvidia/nv-platform.c '"nv_platform"' '"nv_p40_platform"'
# 5. UVM
sub nvidia-uvm/uvm.c '"nvidia-uvm"' '"nvidia-p40-uvm"'
sub nvidia-uvm/uvm_procfs.c '"driver/nvidia-uvm"' '"driver/nvidia-p40-uvm"'
sub nvidia-uvm/uvm_linux.h '"nvidia-uvm: "' '"nvidia-p40-uvm: "'
sed -i 's/NV_KMEM_CACHE_CREATE("/NV_KMEM_CACHE_CREATE("p40_/' nvidia-uvm/*.c
# 6. Claim 10de:1b38 only, and drop the PCI alias so the module is never autoloaded
sub nvidia/nv-pci-table.c '(\.device +=) PCI_ANY_ID' '\1 0x1b38'
sub nvidia/nv-pci-table.c '^MODULE_DEVICE_TABLE\(pci.*' '/* no PCI alias: loaded manually */'
# 7. Exported symbols
grep -rhoE '(NV_)?EXPORT_SYMBOL(_GPL)?\((nvUvm|nvidia_|nv_vma_)[A-Za-z0-9_]+' nvidia nvidia-uvm --include=*.c | sed 's/.*(//' | sort -u > .p40-symbols
[ "$(wc -l < .p40-symbols)" -gt 50 ] || { echo "too few exported symbols found" >&2; exit 1; }
sed 's/.*/s@\\b&\\b@p40_&@g/' .p40-symbols > .p40.sed
find nvidia nvidia-uvm common -name '*.[ch]' -exec sed -i -f .p40.sed {} +
rm .p40.sed
# 8. The NVIDIA license requires a prominent notice in every modified file
n=0
while IFS= read -r f; do
  cmp -s "$f" "$src/$f" && continue
  case $f in *.[ch]) sed -i '1i /* MODIFIED: renamed for nvidia_p40 by rename-p40.sh. Not an original NVIDIA file. */' "$f";;
             *.Kbuild) sed -i '1i # MODIFIED: renamed for nvidia_p40 by rename-p40.sh. Not an original NVIDIA file.' "$f";; esac
  n=$((n+1))
done < <(find nvidia nvidia-uvm common -type f \( -name '*.[ch]' -o -name '*.Kbuild' \))
echo "OK: $(wc -l < .p40-symbols) symbols renamed, $n files modified in $dst"
