#!/bin/bash
# aes67-status.sh — Quick diagnostic for the AES67/RAVENNA driver
# Run as: bash aes67-status.sh

echo "=== Kernel module ==="
lsmod | grep -i ravenna || echo "NOT loaded"

echo ""
echo "=== ALSA devices ==="
aplay -l 2>/dev/null | grep -i "ravenna\|RAVENNA" || echo "RAVENNA device not visible"

echo ""
echo "=== Services ==="
systemctl is-active aes67-lkm    && echo "aes67-lkm:    running" || echo "aes67-lkm:    STOPPED"
systemctl is-active aes67-daemon && echo "aes67-daemon: running" || echo "aes67-daemon: STOPPED"

echo ""
echo "=== Web UI ==="
IP=$(ip route get 1 2>/dev/null | awk '{print $7; exit}')
curl -s -o /dev/null -w "http://${IP}:8080 → HTTP %{http_code}\n" http://localhost:8080/ 2>/dev/null

echo ""
echo "=== PTP status ==="
curl -s http://localhost:8080/api/ptp/config 2>/dev/null | \
    python3 -m json.tool 2>/dev/null || \
    journalctl -u aes67-daemon -n 3 --no-pager | grep -i ptp || \
    echo "Check Web UI → PTP tab"

echo ""
echo "=== Recent daemon logs ==="
journalctl -u aes67-daemon -n 10 --no-pager
