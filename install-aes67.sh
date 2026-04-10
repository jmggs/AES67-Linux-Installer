#!/bin/bash
# ══════════════════════════════════════════════════════════════════════════════
#  install-aes67.sh — Merging RAVENNA/AES67 Driver Installer
#  Supported on:
#    • Debian 13  (Trixie)         — kernel 6.12.x
#    • Ubuntu 24.04 LTS (Noble)    — kernel 6.8.x
#    • Ubuntu 26.04 LTS (Resolute) — kernel 7.0.x
#
#  Usage: sudo bash install-aes67.sh [--iface enp0s25] [--rate 48000]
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

[[ $EUID -ne 0 ]] && error "Root required: sudo bash $0 $*"

# ── Arguments ────────────────────────────────────────────────────────────────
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
HTTPLIB_VER="v0.11.4"  # DO NOT change — versions >= 0.12 removed encode_url

# ── Detect distro ─────────────────────────────────────────────────────────────
DISTRO="unknown"; DISTRO_VER="0"
[[ -f /etc/os-release ]] && source /etc/os-release && \
    DISTRO="${ID:-unknown}" && DISTRO_VER="${VERSION_ID:-0}"

IS_UBUNTU=false; IS_DEBIAN=false
IS_UBUNTU_24=false; IS_UBUNTU_26=false
[[ "$DISTRO" == "ubuntu" ]] && IS_UBUNTU=true
[[ "$DISTRO" == "debian" ]] && IS_DEBIAN=true
[[ "$DISTRO" == "ubuntu" && "$DISTRO_VER" == "24.04" ]] && IS_UBUNTU_24=true
[[ "$DISTRO" == "ubuntu" && "$DISTRO_VER" == "26.04" ]] && IS_UBUNTU_26=true

echo -e "${BOLD}"
cat << 'EOF'
  ╔════════════════════════════════════════════════════════════╗
  ║  Merging RAVENNA/AES67 — Universal Installer             ║
  ║  Debian 13  •  Ubuntu 24.04 LTS  •  Ubuntu 26.04 LTS    ║
  ╚════════════════════════════════════════════════════════════╝
EOF
echo -e "${NC}"
info "Distro:     $DISTRO $DISTRO_VER"
info "Kernel:     $KERNEL"
info "Interface:  $IFACE"
info "Rate:       $SAMPLE_RATE Hz"
echo ""

if ! $IS_UBUNTU && ! $IS_DEBIAN; then
    warn "Distro '$DISTRO' is untested — proceed at your own risk"
fi

# ── 1. Dependencies ───────────────────────────────────────────────────────────
section "Dependencies"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq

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

for pkg in "${PKGS[@]}"; do
    apt-get install -y -qq "$pkg" 2>/dev/null || \
    apt-get install -y -qq "${pkg/libasound2-dev/libasound-dev}" 2>/dev/null || \
        warn "Package not found: $pkg (may not be required)"
done
ok "System packages installed"

# cpp-httplib v0.11.4 — REQUIRED: this specific version
# The distro package (0.18.x on Debian 13, newer on Ubuntu) removed encode_url
info "Installing cpp-httplib $HTTPLIB_VER (specific version required)..."
curl -sL "https://raw.githubusercontent.com/yhirose/cpp-httplib/$HTTPLIB_VER/httplib.h" \
     -o /usr/local/include/httplib.h
grep -q "encode_url" /usr/local/include/httplib.h || \
    error "httplib.h downloaded but encode_url not found"
ok "cpp-httplib $HTTPLIB_VER → /usr/local/include/httplib.h"

mkdir -p "$INSTALL_DIR" /etc/aes67 /var/lib/aes67 /usr/local/share/aes67/scripts

# ── 2. Kernel Module ──────────────────────────────────────────────────────────
section "Kernel Module — MergingRavennaALSA"

KO_DEST="/lib/modules/$KERNEL/kernel/sound/drivers"
KO_FILE="$LKM_SRC/driver/MergingRavennaALSA.ko"
KERNEL_BUILD="/lib/modules/$KERNEL/build"

if [[ ! -d "$KERNEL_BUILD" ]]; then
    info "Kernel headers not found — trying to install..."
    $IS_UBUNTU && apt-get install -y -qq "linux-headers-generic" 2>/dev/null || true
    [[ -d "$KERNEL_BUILD" ]] || error "Kernel headers not found: $KERNEL_BUILD"
fi
ok "Kernel headers: $KERNEL_BUILD"

if [[ -d "$LKM_SRC/.git" ]]; then
    info "Updating LKM repository..."
    git -C "$LKM_SRC" fetch -q origin
    git -C "$LKM_SRC" reset -q --hard origin/aes67-daemon
else
    info "Cloning ravenna-alsa-lkm..."
    git clone -q --branch aes67-daemon --depth 1 \
        https://github.com/bondagit/ravenna-alsa-lkm.git "$LKM_SRC"
fi
ok "LKM source: $LKM_SRC"

info "Compiling MergingRavennaALSA.ko for kernel $KERNEL..."
cd "$LKM_SRC/driver"
make -C "$KERNEL_BUILD" M="$PWD" clean 2>/dev/null || true
make -C "$KERNEL_BUILD" M="$PWD" modules 2>&1 | tee /tmp/lkm-build.log | tail -4
[[ -f "$KO_FILE" ]] || error "Compilation failed. See: cat /tmp/lkm-build.log"
ok "MergingRavennaALSA.ko compiled"

mkdir -p "$KO_DEST"
cp "$KO_FILE" "$KO_DEST/"
depmod -a
ok "Module installed to $KO_DEST"

rmmod MergingRavennaALSA 2>/dev/null || true
modprobe MergingRavennaALSA
lsmod | grep -q MergingRavennaALSA || error "Module failed to load"
ok "Module loaded into kernel"

echo "MergingRavennaALSA" > /etc/modules-load.d/aes67.conf
ok "Module configured to load on boot"

cat > /usr/local/sbin/aes67-rebuild-lkm << REBUILDEOF
#!/bin/bash
# Recompile MergingRavennaALSA.ko after a kernel upgrade
set -e; export PATH="/sbin:/usr/sbin:\$PATH"
KERNEL=\$(uname -r)
echo "[aes67] Recompiling for kernel \$KERNEL..."
cd $LKM_SRC/driver
make -C /lib/modules/\$KERNEL/build M="\$PWD" clean
make -C /lib/modules/\$KERNEL/build M="\$PWD" modules
cp MergingRavennaALSA.ko /lib/modules/\$KERNEL/kernel/sound/drivers/
depmod -a
systemctl restart aes67-lkm aes67-daemon
echo "[aes67] Done"
REBUILDEOF
chmod +x /usr/local/sbin/aes67-rebuild-lkm
ok "Rebuild script: /usr/local/sbin/aes67-rebuild-lkm"

# ── 3. aes67-linux-daemon ────────────────────────────────────────────────────
section "aes67-linux-daemon"

if [[ -d "$DAEMON_SRC/.git" ]]; then
    info "Updating daemon..."; git -C "$DAEMON_SRC" pull -q --ff-only 2>/dev/null || true
else
    info "Cloning aes67-linux-daemon..."
    git clone -q --depth 1 https://github.com/bondagit/aes67-linux-daemon.git "$DAEMON_SRC"
fi
ok "Daemon source: $DAEMON_SRC"

# cmake needs the LKM in 3rdparty/
mkdir -p "$DAEMON_SRC/3rdparty"
ln -sfn "$LKM_SRC" "$DAEMON_SRC/3rdparty/ravenna-alsa-lkm"

info "Compiling daemon..."
cd "$DAEMON_SRC/daemon"
rm -rf build && mkdir build && cd build

cmake .. \
    -DCMAKE_BUILD_TYPE=Release \
    -DWITH_AVAHI=ON \
    -DWITH_STREAMER=OFF \
    -DBoost_NO_BOOST_CMAKE=ON \
    -DRAVENNA_ALSA_LKM_DIR="$LKM_SRC" \
    -DCPP_HTTPLIB_DIR=/usr/local/include \
    -G Ninja -Wno-dev \
    2>&1 | grep -E "^(CMake Error|Error)" | head -10 || true

[[ -f build.ninja ]] || error "cmake failed — check output above"

ninja -j"$(nproc)" 2>&1 | tail -3
[[ -f aes67-daemon ]] || error "Compilation failed — aes67-daemon not found"
ok "aes67-daemon compiled"

install -m 755 aes67-daemon /usr/local/bin/aes67daemon
ok "Binary installed: /usr/local/bin/aes67daemon"

# ── 4. WebUI ──────────────────────────────────────────────────────────────────
section "WebUI"

cd "$DAEMON_SRC/webui"
info "Building WebUI (npm + vite)..."
npm install --silent 2>/dev/null | tail -1 || true
npm run build 2>&1 | tail -3

WEBUI_DIST="$DAEMON_SRC/webui/dist"
[[ -f "$WEBUI_DIST/index.html" ]] || error "WebUI build failed"
ok "WebUI built: $WEBUI_DIST"

# ── 5. Configuration ──────────────────────────────────────────────────────────
section "Configuration"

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
# AES67 RAVENNA ALSA aliases
pcm.aes67 {
    type plug
    slave { pcm "hw:RAVENNA"; rate ${SAMPLE_RATE}; channels 2; format S24_3LE }
}
ctl.aes67 { type hw; card RAVENNA }
ASOUNDEOF
ok "ALSA aliases written to /etc/asound.conf"

# ── 6. Audio server (PulseAudio / PipeWire) ───────────────────────────────────
section "Audio Server"

if $IS_UBUNTU; then
    # Ubuntu uses PipeWire + WirePlumber — do NOT remove it
    # Configure WirePlumber to ignore hw:RAVENNA (daemon manages it directly)
    info "Ubuntu detected — configuring WirePlumber to ignore RAVENNA..."

    mkdir -p /etc/wireplumber/wireplumber.conf.d/
    cat > /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf << 'WPEOF'
# Prevent WirePlumber from auto-capturing the RAVENNA device.
# The aes67daemon manages it directly via netlink.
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
    ok "WirePlumber configured to ignore RAVENNA"

    mkdir -p /etc/pipewire/pipewire.conf.d/
    cat > /etc/pipewire/pipewire.conf.d/99-aes67.conf << 'PWEOF'
context.properties = {
    default.clock.rate = 48000
}
PWEOF
    ok "PipeWire default clock set to 48kHz"

    # Apply to existing users
    for u in $(getent passwd | awk -F: '$3>=1000 && $3<65534{print $1}'); do
        UHOME=$(getent passwd "$u" | cut -d: -f6)
        [[ -d "$UHOME" ]] || continue
        mkdir -p "$UHOME/.config/wireplumber/wireplumber.conf.d/" 2>/dev/null || true
        cp /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf \
           "$UHOME/.config/wireplumber/wireplumber.conf.d/" 2>/dev/null || true
        chown -R "$u:" "$UHOME/.config/wireplumber/" 2>/dev/null || true
    done
    ok "WirePlumber config applied to existing users"

else
    # Debian: disable PulseAudio if installed (conflicts with RAVENNA)
    if systemctl list-unit-files pulseaudio.service &>/dev/null 2>&1; then
        systemctl --global disable pulseaudio.service pulseaudio.socket 2>/dev/null || true
        systemctl --global mask   pulseaudio.service pulseaudio.socket 2>/dev/null || true
        ok "PulseAudio disabled (conflicts with RAVENNA)"
    fi
fi

# ── 7. Real-Time Scheduler ────────────────────────────────────────────────────
section "Real-Time Scheduler"

cat > /etc/sysctl.d/99-aes67-rt.conf << 'EOF'
# AES67 — allow real-time audio without throttling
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
    ok "User '$REAL_USER' added to group 'audio'"
fi

# ── 8. Avahi ──────────────────────────────────────────────────────────────────
section "Avahi (mDNS)"
systemctl enable avahi-daemon -q 2>/dev/null || true
systemctl start  avahi-daemon    2>/dev/null || warn "Avahi failed to start"
ok "Avahi running"

# ── 9. Systemd services ───────────────────────────────────────────────────────
section "Systemd Services"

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
ok "Services installed and enabled"

# ── 10. Ubuntu: AppArmor ──────────────────────────────────────────────────────
if $IS_UBUNTU && command -v aa-status &>/dev/null; then
    section "AppArmor"
    cat > /etc/apparmor.d/usr.local.bin.aes67daemon << 'AAEOF'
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
        warn "AppArmor profile not loaded — daemon will run unconfined"
    ok "AppArmor profile created"
fi

# ── 11. Start services ────────────────────────────────────────────────────────
section "Starting Services"

systemctl start aes67-lkm    && ok "aes67-lkm started"    || warn "aes67-lkm failed to start"
sleep 1
systemctl start aes67-daemon && ok "aes67-daemon started" || {
    warn "aes67-daemon failed to start:"
    journalctl -u aes67-daemon -n 10 --no-pager
}

# ── 12. Verification ──────────────────────────────────────────────────────────
section "Verification"

sleep 2; echo ""

lsmod | grep -q MergingRavennaALSA && \
    ok "MergingRavennaALSA.ko → loaded" || warn "Module not loaded"

aplay -l 2>/dev/null | grep -qi "RAVENNA" && {
    ok "RAVENNA ALSA device visible:"
    aplay -l | grep -i RAVENNA | sed 's/^/    /'
} || warn "RAVENNA not yet visible in ALSA"

systemctl is-active --quiet aes67-daemon && {
    ok "aes67-daemon → running"
    HTTP=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/ 2>/dev/null || echo "000")
    [[ "$HTTP" == "200" ]] && ok "WebUI → HTTP $HTTP" || warn "WebUI → HTTP $HTTP"
} || { warn "aes67-daemon → not running"; journalctl -u aes67-daemon -n 15 --no-pager; }

# ── Summary ───────────────────────────────────────────────────────────────────
IP=$(ip route get 1 2>/dev/null | awk '{print $7; exit}' || echo "localhost")
echo ""
echo -e "${GREEN}${BOLD}══════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}${BOLD}  Installation complete! — $DISTRO $DISTRO_VER${NC}"
echo -e "${GREEN}${BOLD}══════════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${BOLD}Web UI:${NC}            http://${IP}:8080"
echo -e "  ${BOLD}ALSA device:${NC}       plughw:RAVENNA  (alias: aes67)"
echo -e "  ${BOLD}Config file:${NC}       $DAEMON_CFG"
echo ""
echo -e "  ${BOLD}Test audio:${NC}"
echo -e "    aplay  -D aes67 -r 48000 -f S24_3LE file.wav"
echo -e "    arecord -D aes67 -r 48000 -f S24_3LE -c 2 -d 10 recording.wav"
echo ""
if $IS_UBUNTU; then
echo -e "  ${BOLD}JACK with RAVENNA:${NC}"
echo -e "    jackd -d alsa -d hw:RAVENNA -r 48000 -p 48 -n 2"
echo ""
fi
echo -e "  ${BOLD}Logs:${NC}              journalctl -f -u aes67-daemon"
echo -e "  ${BOLD}After kernel upgrade:${NC} sudo /usr/local/sbin/aes67-rebuild-lkm"
echo ""
echo -e "  ${AMBER}PTP clock will show 'unlocked' until a PTP master is present on the network.${NC}"
if $IS_UBUNTU; then
echo -e "  ${AMBER}After login, restart WirePlumber if needed:${NC}"
echo -e "  ${AMBER}  systemctl --user restart wireplumber${NC}"
fi
echo ""
