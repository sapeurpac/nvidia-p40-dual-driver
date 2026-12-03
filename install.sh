#!/bin/bash
# Optional: load the P40 driver and its thermal guard at boot, and add the "p40" command.
# Usage: sudo ./install.sh | sudo ./install.sh --uninstall      Run it again after each ./build.sh.
# Everything goes to a root-owned directory, because it runs as root.
set -euo pipefail
B=$(dirname "$(readlink -f "$0")"); D=/usr/local/lib/p40; K=$(uname -r); U=${SUDO_USER:-}
UNIT=/etc/systemd/system/p40.service; SUDOERS=/etc/sudoers.d/p40; CMD=/usr/local/bin/p40
[ "$(id -u)" = 0 ] && [ -n "$U" ] && [ "$U" != root ] || { echo "run this with sudo from your own account" >&2; exit 1; }
if [ "${1:-}" = --uninstall ]; then
  systemctl disable p40.service 2>/dev/null || true
  rm -f $UNIT $SUDOERS $CMD /var/lib/p40/loading; rm -rf $D; systemctl daemon-reload
  echo "uninstalled. The driver stays loaded until the next reboot."; exit 0
fi
[ -f "$B/modules/$K/nvidia_p40.ko" ] && [ -f "$B/userspace/libcuda.so.1" ] || { echo "run ./build.sh first (kernel $K)" >&2; exit 1; }
[[ $U =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "unsupported user name: $U" >&2; exit 1; }
mkdir -p "$D/modules/$K" "$D/userspace"
install -o root -g root -m 755 "$B"/{p40ctl,p40-run,p40-guard} "$D/"
install -o root -g root -m 644 "$B/modules/$K"/*.ko "$D/modules/$K/"
cp -rP --remove-destination "$B/userspace/." "$D/userspace/"
chown -hR root:root "$D"; chmod -R go-w "$D"
cat > $UNIT <<X
[Unit]
Description=Tesla P40 (renamed NVIDIA 580 driver and thermal guard)
After=systemd-modules-load.service systemd-logind.service dbus.service
Wants=systemd-logind.service
Before=libvirtd.service
# Emergency switch: add "nop40" to the kernel command line
ConditionKernelCommandLine=!nop40
[Service]
Type=oneshot
RemainAfterExit=yes
Environment=SUDO_USER=$U
ExecStart=$D/p40ctl boot
ExecStop=$D/p40ctl unload
TimeoutStartSec=180
TimeoutStopSec=60
[Install]
WantedBy=multi-user.target
X
cat > $CMD <<'X'
#!/bin/bash
# p40 CMD...   run CMD on the Tesla P40, as yourself        p40   show the state
D=/usr/local/lib/p40
[ $# -gt 0 ] || exec sudo -n $D/p40ctl status
exec sudo -n $D/p40ctl run env "PATH=$D/userspace:$PATH" "LD_LIBRARY_PATH=$D/userspace${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "TERM=${TERM:-dumb}" "$@"
X
chmod 755 $CMD
# Passwordless only for "run" (the command is executed as $U with no-new-privs) and "status"
T=$(mktemp); echo "$U ALL=(root) NOPASSWD: $D/p40ctl run *, $D/p40ctl status" > "$T"
visudo -cqf "$T" || { echo "sudoers check failed" >&2; rm -f "$T"; exit 1; }
install -o root -g root -m 440 "$T" $SUDOERS; rm -f "$T"
systemctl daemon-reload; systemctl enable -q p40.service
echo "installed for $U. The P40 will be loaded at the next boot. Commands: p40, p40 nvidia-smi, p40 <program>"
