#!/bin/bash
# ══════════════════════════════════════════════════════════════════════════════
#  install-aes67.sh — Merging RAVENNA/AES67 Driver
#  Suportado em:
#    • Debian 13  (Trixie)    — kernel 6.12.x
#    • Ubuntu 24.04 LTS       — kernel 6.8.x
#    • Ubuntu 26.04 LTS       — kernel 7.0.x
#
#  Uso: sudo bash install-aes67.sh [--iface enp0s25] [--rate 48000]
# ══════════════════════════════════════════════════════════════════════════════
set -euo pipefail
export PATH="/sbin:/usr/sbin:/usr/local/sbin:$PATH"

RED='\033[0;31m'; GREEN='\033[0;32m'; AMBER='\033[0;33m'
BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${BLUE}[•]${NC} $*"; }
ok()      { echo -e "${GREEN}[✓]${NC} $*"; }
warn()    { echo -e "${AMBER}[!]${NC} $*"; }
error()   { echo -e "${RED}[✗]${NC} $*"; exit 1; }
section() { echo -e "\n${BOLD}━━ $* ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; }

[[ $EUID -ne 0 ]] && error "Requer root: sudo bash $0 $*"

# ── Parâmetros ───────────────────────────────────────────────────────────────
IFACE=""; SAMPLE_RATE=48000
while [[ $# -gt 0 ]]; do
    case "$1" in --iface) IFACE="$2"; shift 2 ;;
                 --rate)  SAMPLE_RATE="$2"; shift 2 ;;
                 *) shift ;; esac
done
[[ -z "$IFACE" ]] && IFACE=$(ip route 2>/dev/null | awk '/default/{print $5; exit}')
[[ -z "$IFACE" ]] && IFACE="eth0"

KERNEL=$(uname -r)
INSTALL_DIR="/opt/aes67"
LKM_SRC="$INSTALL_DIR/ravenna-alsa-lkm"
DAEMON_SRC="$INSTALL_DIR/aes67-linux-daemon"
DAEMON_CFG="/etc/aes67/daemon.conf"
DAEMON_STATUS="/var/lib/aes67/status.json"
HTTPLIB_VER="v0.11.4"  # NÃO mudar — versões >= 0.12 removeram encode_url

# ── Detetar distro ───────────────────────────────────────────────────────────
DISTRO="unknown"; DISTRO_VER="0"
if [[ -f /etc/os-release ]]; then
    source /etc/os-release
    DISTRO="${ID:-unknown}"
    DISTRO_VER="${VERSION_ID:-0}"
fi

# Normalizar: ubuntu 24.04 / 26.04 / debian 13
IS_UBUNTU=false; IS_DEBIAN=false
IS_UBUNTU_24=false; IS_UBUNTU_26=false
[[ "$DISTRO" == "ubuntu" ]] && IS_UBUNTU=true
[[ "$DISTRO" == "debian" ]] && IS_DEBIAN=true
[[ "$DISTRO" == "ubuntu" && "$DISTRO_VER" == "24.04" ]] && IS_UBUNTU_24=true
[[ "$DISTRO" == "ubuntu" && "$DISTRO_VER" == "26.04" ]] && IS_UBUNTU_26=true

echo -e "${BOLD}"
cat << 'EOF'
  ╔════════════════════════════════════════════════════════════╗
  ║  Merging RAVENNA/AES67 — Instalador Universal            ║
  ║  Debian 13  •  Ubuntu 24.04 LTS  •  Ubuntu 26.04 LTS    ║
  ╚════════════════════════════════════════════════════════════╝
EOF
echo -e "${NC}"
info "Distro:     $DISTRO $DISTRO_VER"
info "Kernel:     $KERNEL"
info "Interface:  $IFACE"
info "Rate:       $SAMPLE_RATE Hz"
echo ""

# Validação da distro
if ! $IS_UBUNTU && ! $IS_DEBIAN; then
    warn "Distro '$DISTRO' não testada — continua por tua conta e risco"
fi
if $IS_UBUNTU && [[ "$DISTRO_VER" != "24.04" && "$DISTRO_VER" != "26.04" ]]; then
    warn "Ubuntu $DISTRO_VER não testado — apenas 24.04 e 26.04 são suportados"
fi

# ── 1. Dependências ───────────────────────────────────────────────────────────
section "Dependências"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq

# Pacotes base (comuns a todas as distros)
PKGS=(
    build-essential
    "linux-headers-$KERNEL"
    git curl pkg-config
    cmake ninja-build
    libboost-dev libboost-system-dev libboost-thread-dev
    libboost-program-options-dev libboost-log-dev
    libavahi-client-dev avahi-daemon
    libasound2-dev libconfig++-dev
    nodejs npm
    linuxptp ethtool alsa-utils kmod
)

# Ubuntu 26.04: libasound2-dev pode chamar-se libasound-dev
if $IS_UBUNTU_26; then
    PKGS+=( "linux-tools-$KERNEL" )
fi

# Instalar — ignorar erros em pacotes individuais, tentar alternativas
for pkg in "${PKGS[@]}"; do
    apt-get install -y -qq "$pkg" 2>/dev/null || \
    apt-get install -y -qq "${pkg/libasound2-dev/libasound-dev}" 2>/dev/null || \
        warn "Pacote não encontrado: $pkg (pode não ser necessário)"
done
ok "Dependências instaladas"

# cpp-httplib v0.11.4 — OBRIGATÓRIO esta versão específica
# O pacote do apt (0.18.x no Debian 13, 0.14+ no Ubuntu) não tem encode_url
info "A instalar cpp-httplib $HTTPLIB_VER (versão específica necessária)..."
curl -sL "https://raw.githubusercontent.com/yhirose/cpp-httplib/$HTTPLIB_VER/httplib.h" \
     -o /usr/local/include/httplib.h
grep -q "encode_url" /usr/local/include/httplib.h || \
    error "httplib.h descarregado mas encode_url não encontrado"
ok "cpp-httplib $HTTPLIB_VER → /usr/local/include/httplib.h"

mkdir -p "$INSTALL_DIR" /etc/aes67 /var/lib/aes67 /usr/local/share/aes67/scripts

# ── 2. Kernel Module ──────────────────────────────────────────────────────────
section "Kernel Module MergingRavennaALSA"

KO_DEST="/lib/modules/$KERNEL/kernel/sound/drivers"
KO_FILE="$LKM_SRC/driver/MergingRavennaALSA.ko"
KERNEL_BUILD="/lib/modules/$KERNEL/build"

# Verificar headers
if [[ ! -d "$KERNEL_BUILD" ]]; then
    info "Headers não encontrados — a tentar instalar..."
    # Ubuntu tem metapacotes diferentes
    if $IS_UBUNTU; then
        apt-get install -y -qq "linux-headers-$(uname -r)" 2>/dev/null || \
        apt-get install -y -qq "linux-headers-generic" 2>/dev/null || true
    fi
    [[ -d "$KERNEL_BUILD" ]] || error "Headers do kernel não encontrados: $KERNEL_BUILD"
fi
ok "Headers: $KERNEL_BUILD"

# Clonar/atualizar LKM
if [[ -d "$LKM_SRC/.git" ]]; then
    info "A atualizar LKM..."
    git -C "$LKM_SRC" fetch -q origin
    git -C "$LKM_SRC" reset -q --hard origin/aes67-daemon
else
    info "A clonar ravenna-alsa-lkm..."
    git clone -q --branch aes67-daemon --depth 1 \
        https://github.com/bondagit/ravenna-alsa-lkm.git "$LKM_SRC"
fi
ok "LKM source: $LKM_SRC"

# Compilar
info "A compilar MergingRavennaALSA.ko para kernel $KERNEL..."
cd "$LKM_SRC/driver"
make -C "$KERNEL_BUILD" M="$PWD" clean 2>/dev/null || true
if ! make -C "$KERNEL_BUILD" M="$PWD" modules 2>&1 | tee /tmp/lkm-build.log | tail -4; then
    error "Compilação falhou. Ver: cat /tmp/lkm-build.log"
fi
[[ -f "$KO_FILE" ]] || error "MergingRavennaALSA.ko não encontrado após compilação"
ok "MergingRavennaALSA.ko compilado"

# Instalar
mkdir -p "$KO_DEST"
cp "$KO_FILE" "$KO_DEST/"
depmod -a
ok "Módulo instalado em $KO_DEST"

# Carregar agora
rmmod MergingRavennaALSA 2>/dev/null || true
modprobe MergingRavennaALSA
lsmod | grep -q MergingRavennaALSA || error "Módulo não carregou"
ok "Módulo carregado no kernel"

echo "MergingRavennaALSA" > /etc/modules-load.d/aes67.conf
ok "Configurado para arrancar no boot"

# Script de recompilação pós-upgrade do kernel
cat > /usr/local/sbin/aes67-rebuild-lkm << REBUILDEOF
#!/bin/bash
set -e; export PATH="/sbin:/usr/sbin:\$PATH"
KERNEL=\$(uname -r)
echo "[aes67] A recompilar para kernel \$KERNEL..."
cd $LKM_SRC/driver
make -C /lib/modules/\$KERNEL/build M="\$PWD" clean
make -C /lib/modules/\$KERNEL/build M="\$PWD" modules
cp MergingRavennaALSA.ko /lib/modules/\$KERNEL/kernel/sound/drivers/
depmod -a
systemctl restart aes67-lkm aes67-daemon
echo "[aes67] OK"
REBUILDEOF
chmod +x /usr/local/sbin/aes67-rebuild-lkm
ok "Script de recompilação: /usr/local/sbin/aes67-rebuild-lkm"

# ── 3. aes67-linux-daemon ────────────────────────────────────────────────────
section "aes67-linux-daemon"

if [[ -d "$DAEMON_SRC/.git" ]]; then
    info "A atualizar daemon..."; git -C "$DAEMON_SRC" pull -q --ff-only 2>/dev/null || true
else
    info "A clonar aes67-linux-daemon..."
    git clone -q --depth 1 https://github.com/bondagit/aes67-linux-daemon.git "$DAEMON_SRC"
fi
ok "Daemon source: $DAEMON_SRC"

# Symlink necessário para o cmake encontrar o LKM
mkdir -p "$DAEMON_SRC/3rdparty"
ln -sfn "$LKM_SRC" "$DAEMON_SRC/3rdparty/ravenna-alsa-lkm"

info "A compilar daemon..."
cd "$DAEMON_SRC/daemon"
rm -rf build && mkdir build && cd build

cmake .. \
    -DCMAKE_BUILD_TYPE=Release \
    -DWITH_AVAHI=ON \
    -DWITH_STREAMER=OFF \
    -DBoost_NO_BOOST_CMAKE=ON \
    -DRAVENNA_ALSA_LKM_DIR="$LKM_SRC" \
    -DCPP_HTTPLIB_DIR=/usr/local/include \
    -G Ninja \
    -Wno-dev \
    2>&1 | grep -E "^(CMake Error|--|Error)" | head -15 || true

[[ -f build.ninja ]] || error "cmake falhou — ver saída acima"

ninja -j"$(nproc)" 2>&1 | tail -3
[[ -f aes67-daemon ]] || error "Compilação falhou"
ok "aes67-daemon compilado"

install -m 755 aes67-daemon /usr/local/bin/aes67daemon
ok "Binário: /usr/local/bin/aes67daemon"

# ── 4. WebUI ──────────────────────────────────────────────────────────────────
section "WebUI"

cd "$DAEMON_SRC/webui"
info "A compilar WebUI (npm + vite)..."
npm install --silent 2>/dev/null | tail -1 || true
npm run build 2>&1 | tail -3

WEBUI_DIST="$DAEMON_SRC/webui/dist"
[[ -f "$WEBUI_DIST/index.html" ]] || error "Build WebUI falhou"
ok "WebUI compilada: $WEBUI_DIST"

# ── 5. Configuração ───────────────────────────────────────────────────────────
section "Configuração"

case $SAMPLE_RATE in
    44100) TIC=44 ;; 48000) TIC=48 ;; 96000) TIC=96 ;; *) TIC=48; SAMPLE_RATE=48000 ;;
esac

cat > "$DAEMON_CFG" << CONFEOF
{
    "interface_name": "${IFACE}",
    "http_port": 8080,
    "rtsp_port": 8854,
    "log_severity": 2,
    "syslog_proto": "none",
    "rtp_mcast_base": "239.2.0.1",
    "rtp_port": 5004,
    "ptp_domain": 0,
    "ptp_dscp": 46,
    "playout_delay": 0,
    "tic_frame_size_at_1fs": ${TIC},
    "max_tic_frame_size": 1024,
    "sample_rate": ${SAMPLE_RATE},
    "sap_mcast_addr": "239.255.255.255",
    "sap_interval": 30,
    "status_file": "${DAEMON_STATUS}",
    "http_base_dir": "${WEBUI_DIST}",
    "auto_sinks_update": true,
    "streamer_enabled": false
}
CONFEOF
ok "Config: $DAEMON_CFG"

cat > "$DAEMON_STATUS" << 'EOF'
{ "sources": [], "sinks": [] }
EOF

cat > /etc/asound.conf << ASOUNDEOF
pcm.aes67 {
    type plug
    slave { pcm "hw:RAVENNA"; rate ${SAMPLE_RATE}; channels 2; format S24_3LE }
}
ctl.aes67 { type hw; card RAVENNA }
ASOUNDEOF
ok "ALSA aliases: /etc/asound.conf"

# ── 6. Servidor de áudio (PulseAudio / PipeWire) ─────────────────────────────
section "Servidor de Áudio"

if $IS_UBUNTU; then
    # Ubuntu usa PipeWire + WirePlumber por default
    # NÃO matar — configurar para ignorar o dispositivo RAVENNA
    info "Ubuntu detetado — a configurar PipeWire para ignorar RAVENNA..."

    # WirePlumber rule: não capturar automaticamente hw:RAVENNA
    mkdir -p /etc/wireplumber/wireplumber.conf.d/
    cat > /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf << 'WPEOF'
# Impede WirePlumber de capturar o dispositivo RAVENNA automaticamente.
# O aes67daemon gere-o directamente via netlink.
monitor.alsa.rules = [
  {
    matches = [ { node.name = "~*RAVENNA*" } ]
    actions = { update-props = { node.disabled = true } }
  }
  {
    matches = [ { node.name = "~*Merging*" } ]
    actions = { update-props = { node.disabled = true } }
  }
]
WPEOF
    ok "WirePlumber configurado para não capturar RAVENNA"

    # PipeWire config base
    mkdir -p /etc/pipewire/pipewire.conf.d/
    cat > /etc/pipewire/pipewire.conf.d/99-aes67.conf << 'PWEOF'
context.properties = {
    default.clock.rate = 48000
}
PWEOF
    ok "PipeWire clock configurado para 48kHz"

    # Aplicar a todos os utilizadores existentes
    for u in $(getent passwd | awk -F: '$3>=1000 && $3<65534{print $1}'); do
        UHOME=$(getent passwd "$u" | cut -d: -f6)
        [[ -d "$UHOME" ]] || continue
        # Copiar configs de wireplumber para home do utilizador se necessário
        mkdir -p "$UHOME/.config/wireplumber/wireplumber.conf.d/" 2>/dev/null || true
        cp /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf \
           "$UHOME/.config/wireplumber/wireplumber.conf.d/" 2>/dev/null || true
        chown -R "$u:" "$UHOME/.config/wireplumber/" 2>/dev/null || true
    done
    ok "Configuração WirePlumber aplicada a utilizadores existentes"

else
    # Debian: desativar PulseAudio (se instalado)
    if systemctl list-unit-files pulseaudio.service &>/dev/null; then
        systemctl --global disable pulseaudio.service pulseaudio.socket 2>/dev/null || true
        systemctl --global mask   pulseaudio.service pulseaudio.socket 2>/dev/null || true
        ok "PulseAudio desativado"
    fi
fi

# ── 7. RT Scheduler ──────────────────────────────────────────────────────────
section "Real-Time"

cat > /etc/sysctl.d/99-aes67-rt.conf << 'EOF'
kernel.sched_rt_runtime_us  = -1
net.core.rmem_max           = 16777216
net.core.wmem_max           = 16777216
net.core.netdev_max_backlog = 5000
EOF
sysctl -p /etc/sysctl.d/99-aes67-rt.conf -q
ok "kernel.sched_rt_runtime_us = -1"

cat > /etc/security/limits.d/99-aes67.conf << 'EOF'
@audio - rtprio  95
@audio - memlock unlimited
@audio - nice    -10
EOF

REAL_USER="${SUDO_USER:-}"
if [[ -n "$REAL_USER" && "$REAL_USER" != "root" ]]; then
    usermod -aG audio "$REAL_USER"
    ok "Utilizador '$REAL_USER' → grupo 'audio'"
fi

# Ubuntu: adicionar ao grupo audio pode não ser suficiente
# O rtkit-daemon gere prioridades RT no Ubuntu
if $IS_UBUNTU && dpkg -s rtkit &>/dev/null 2>&1; then
    ok "rtkit instalado — prioridades RT geridas automaticamente"
fi

# ── 8. Avahi ──────────────────────────────────────────────────────────────────
section "Avahi"
systemctl enable avahi-daemon -q 2>/dev/null || true
systemctl start  avahi-daemon    2>/dev/null || warn "Avahi não iniciou"
ok "Avahi ativo (mDNS)"

# ── 9. Systemd ────────────────────────────────────────────────────────────────
section "Serviços systemd"

cat > /etc/systemd/system/aes67-lkm.service << 'EOF'
[Unit]
Description=Merging RAVENNA/AES67 Kernel Module
DefaultDependencies=no
Before=aes67-daemon.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/sbin/modprobe MergingRavennaALSA
ExecStop=/sbin/rmmod MergingRavennaALSA
StandardOutput=journal

[Install]
WantedBy=multi-user.target
EOF

cat > /etc/systemd/system/aes67-daemon.service << SVEOF
[Unit]
Description=AES67 Linux Daemon (Merging RAVENNA/AES67)
After=network-online.target avahi-daemon.service aes67-lkm.service
Requires=aes67-lkm.service
Wants=network-online.target avahi-daemon.service

[Service]
Type=simple
ExecStartPre=/bin/sleep 1
ExecStart=/usr/local/bin/aes67daemon -c ${DAEMON_CFG}
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal
SyslogIdentifier=aes67
LimitRTPRIO=95
LimitMEMLOCK=infinity
Nice=-10

[Install]
WantedBy=multi-user.target
SVEOF

systemctl daemon-reload
systemctl enable aes67-lkm aes67-daemon -q
ok "Serviços instalados e ativados"

# ── 10. Ubuntu: AppArmor (se ativo) ──────────────────────────────────────────
if $IS_UBUNTU && command -v aa-status &>/dev/null; then
    section "AppArmor"
    # Criar perfil permissivo para o daemon
    cat > /etc/apparmor.d/usr.local.bin.aes67daemon << 'AAEOF'
# AppArmor profile for aes67daemon
/usr/local/bin/aes67daemon {
    #include <abstractions/base>
    #include <abstractions/nameservice>
    network,
    capability net_admin,
    capability sys_nice,
    /proc/sys/kernel/** r,
    /sys/devices/** r,
    /run/** rw,
    /var/lib/aes67/** rw,
    /etc/aes67/** r,
    /opt/aes67/aes67-linux-daemon/webui/dist/** r,
    /usr/local/bin/aes67daemon mr,
}
AAEOF
    apparmor_parser -r /etc/apparmor.d/usr.local.bin.aes67daemon 2>/dev/null || \
        warn "AppArmor profile não carregado — funcionará em modo não confinado"
    ok "AppArmor profile criado"
fi

# ── 11. Arrancar ──────────────────────────────────────────────────────────────
section "A Iniciar"

systemctl start aes67-lkm    && ok "aes67-lkm iniciado"    || warn "aes67-lkm falhou"
sleep 1
systemctl start aes67-daemon && ok "aes67-daemon iniciado" || {
    warn "aes67-daemon falhou:"
    journalctl -u aes67-daemon -n 10 --no-pager
}

# ── 12. Verificação ───────────────────────────────────────────────────────────
section "Verificação"

sleep 2; echo ""

lsmod | grep -q MergingRavennaALSA && \
    ok "MergingRavennaALSA.ko → carregado" || warn "Módulo não carregado"

aplay -l 2>/dev/null | grep -qi "RAVENNA" && {
    ok "Dispositivo ALSA RAVENNA visível:"
    aplay -l | grep -i RAVENNA | sed 's/^/    /'
} || warn "RAVENNA não visível em ALSA ainda"

systemctl is-active --quiet aes67-daemon && {
    ok "aes67-daemon → ativo"
    HTTP=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/ 2>/dev/null || echo "000")
    [[ "$HTTP" == "200" ]] && ok "WebUI → HTTP $HTTP" || warn "WebUI → HTTP $HTTP"
} || { warn "aes67-daemon → inativo"; journalctl -u aes67-daemon -n 15 --no-pager; }

# ── Resumo ───────────────────────────────────────────────────────────────────
IP=$(ip route get 1 2>/dev/null | awk '{print $7; exit}' || echo "localhost")
echo ""
echo -e "${GREEN}${BOLD}══════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}${BOLD}  Instalação concluída! — $DISTRO $DISTRO_VER${NC}"
echo -e "${GREEN}${BOLD}══════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${BOLD}WebUI:${NC}             http://${IP}:8080"
echo -e "  ${BOLD}Dispositivo ALSA:${NC}  plughw:RAVENNA  (alias: aes67)"
echo -e "  ${BOLD}Config:${NC}            $DAEMON_CFG"
echo ""
echo -e "  ${BOLD}Testar:${NC}"
echo -e "    aplay  -D aes67 -r 48000 -f S24_3LE ficheiro.wav"
echo -e "    arecord -D aes67 -r 48000 -f S24_3LE -c 2 -d 10 grav.wav"
echo ""
if $IS_UBUNTU; then
echo -e "  ${BOLD}Ubuntu — JACK com RAVENNA:${NC}"
echo -e "    apt-get install -y jackd2 qjackctl"
echo -e "    jackd -d alsa -d hw:RAVENNA -r 48000 -p 48 -n 2"
echo ""
fi
echo -e "  ${BOLD}Logs:${NC}              journalctl -f -u aes67-daemon"
echo -e "  ${BOLD}Após upgrade kernel:${NC} sudo /usr/local/sbin/aes67-rebuild-lkm"
echo ""
echo -e "  ${AMBER}PTP clock 'unlocked' até haver PTP master na rede.${NC}"
if $IS_UBUNTU; then
echo -e "  ${AMBER}WirePlumber está configurado para ignorar hw:RAVENNA.${NC}"
echo -e "  ${AMBER}Para rearrancar WirePlumber após login: systemctl --user restart wireplumber${NC}"
fi
echo ""
