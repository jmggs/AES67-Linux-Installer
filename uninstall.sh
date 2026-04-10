#!/bin/bash
# uninstall.sh — Remove the AES67/RAVENNA driver
set -euo pipefail
export PATH="/sbin:/usr/sbin:$PATH"
[[ $EUID -ne 0 ]] && { echo "Root required: sudo bash $0"; exit 1; }

echo "Removing AES67/RAVENNA driver..."

systemctl stop    aes67-daemon 2>/dev/null || true
systemctl stop    aes67-lkm    2>/dev/null || true
systemctl disable aes67-daemon 2>/dev/null || true
systemctl disable aes67-lkm    2>/dev/null || true

rmmod MergingRavennaALSA 2>/dev/null || true

rm -f /etc/systemd/system/aes67-daemon.service
rm -f /etc/systemd/system/aes67-lkm.service
rm -f /etc/modules-load.d/aes67.conf
rm -f /etc/sysctl.d/99-aes67-rt.conf
rm -f /etc/security/limits.d/99-aes67.conf
rm -f /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf 2>/dev/null || true
rm -f /etc/pipewire/pipewire.conf.d/99-aes67.conf 2>/dev/null || true
rm -f /etc/apparmor.d/usr.local.bin.aes67daemon 2>/dev/null || true
rm -f /usr/local/bin/aes67daemon
rm -f /usr/local/sbin/aes67-rebuild-lkm
rm -f "/lib/modules/$(uname -r)/kernel/sound/drivers/MergingRavennaALSA.ko"
depmod -a 2>/dev/null || true
systemctl daemon-reload

echo ""
echo "Removed. The following are kept (remove manually if needed):"
echo "  /opt/aes67/          (source code)"
echo "  /etc/aes67/          (configuration)"
echo "  /var/lib/aes67/      (stream status)"
echo "  /etc/asound.conf     (ALSA aliases)"
echo ""
read -p "Also remove /opt/aes67, /etc/aes67 and /var/lib/aes67? [y/N] " r
[[ "$r" =~ ^[yY]$ ]] && rm -rf /opt/aes67 /etc/aes67 /var/lib/aes67 && echo "Removed."
echo "Uninstall complete."
