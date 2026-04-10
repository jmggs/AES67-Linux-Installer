#!/bin/bash
# Desinstalar AES67/RAVENNA driver
set -euo pipefail
export PATH="/sbin:/usr/sbin:$PATH"
[[ $EUID -ne 0 ]] && { echo "Requer root"; exit 1; }

echo "A remover AES67/RAVENNA driver..."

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
rm -f /usr/local/bin/aes67daemon
rm -f /usr/local/sbin/aes67-rebuild-lkm
rm -rf /lib/modules/$(uname -r)/kernel/sound/drivers/MergingRavennaALSA.ko
depmod -a 2>/dev/null || true

systemctl daemon-reload

echo ""
echo "Removido. Os seguintes ficam intactos (remover manualmente se quiseres):"
echo "  /opt/aes67/          (código fonte)"
echo "  /etc/aes67/          (configuração)"
echo "  /var/lib/aes67/      (status/streams)"
echo "  /etc/asound.conf     (aliases ALSA)"
echo ""
read -p "Remover também /opt/aes67, /etc/aes67 e /var/lib/aes67? [s/N] " r
[[ "$r" =~ ^[sS]$ ]] && rm -rf /opt/aes67 /etc/aes67 /var/lib/aes67 && echo "Removido."
echo "Desinstalação concluída."
