#!/bin/bash
# ══════════════════════════════════════════════════════════
#  AES67/RAVENNA — Comandos de referência rápida
#  Cole num terminal para ver o estado completo do sistema
# ══════════════════════════════════════════════════════════

echo "=== Módulo kernel ==="
lsmod | grep -i ravenna || echo "NÃO carregado"

echo ""
echo "=== Dispositivos ALSA ==="
aplay -l 2>/dev/null | grep -i "ravenna\|RAVENNA" || echo "Dispositivo RAVENNA não visível"

echo ""
echo "=== Serviços ==="
systemctl is-active aes67-lkm    && echo "aes67-lkm:    ativo" || echo "aes67-lkm:    INATIVO"
systemctl is-active aes67-daemon && echo "aes67-daemon: ativo" || echo "aes67-daemon: INATIVO"

echo ""
echo "=== WebUI ==="
IP=$(ip route get 1 2>/dev/null | awk '{print $7; exit}')
curl -s -o /dev/null -w "http://${IP}:8080 → HTTP %{http_code}\n" http://localhost:8080/ 2>/dev/null

echo ""
echo "=== PTP status ==="
curl -s http://localhost:8080/api/ptp/config 2>/dev/null | python3 -m json.tool 2>/dev/null || \
    journalctl -u aes67-daemon -n 3 --no-pager | grep -i ptp || echo "Ver WebUI → tab PTP"

echo ""
echo "=== Últimos logs do daemon ==="
journalctl -u aes67-daemon -n 8 --no-pager
