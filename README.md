# AES67/RAVENNA Linux Installer

One-command installer for the Merging Technologies RAVENNA/AES67 audio driver on Linux.
Sets up the `MergingRavennaALSA` kernel module and the `aes67-linux-daemon` (by bondagit),
giving you a native ALSA audio device (`hw:RAVENNA`) that transmits and receives
professional AES67 audio over Ethernet.

## Supported distributions

| Distro | Version | Kernel | Status |
|--------|---------|--------|--------|
| Debian | 13 (Trixie) | 6.12.x | ✅ Tested |
| Ubuntu | 24.04 LTS (Noble Numbat) | 6.8.x | ✅ Supported |
| Ubuntu | 26.04 LTS (Resolute Raccoon) | 7.0.x | ✅ Supported |

> **Bare metal only** — does not work inside virtual machines.

## Quick start

```bash
sudo bash install-aes67.sh

# Or specify network interface and sample rate:
sudo bash install-aes67.sh --iface enp0s25 --rate 48000
```

The script detects your distro automatically and handles all differences.
Requires an internet connection (~5 minutes on a fast link).

---

## What gets installed

| Component | Description |
|-----------|-------------|
| `MergingRavennaALSA.ko` | Kernel module — creates the `hw:RAVENNA` ALSA device |
| `aes67daemon` | Userspace daemon — manages streams, PTP slave, SAP, mDNS |
| WebUI (React) | Web interface at `http://<ip>:8080` |
| systemd services | `aes67-lkm` + `aes67-daemon` — start automatically on boot |

## Using the ALSA device

```bash
# Check the device is visible
aplay -l | grep RAVENNA

# Send audio to the AES67 network (TX)
aplay -D aes67 -r 48000 -f S24_3LE file.wav
aplay -D plughw:RAVENNA -r 48000 -f S24_3LE -c 2 file.wav

# Receive audio from the AES67 network (RX)
arecord -D aes67 -r 48000 -f S24_3LE -c 2 -d 30 recording.wav

# JACK
jackd -d alsa -d hw:RAVENNA -r 48000 -p 48 -n 2
```

## Web UI

Open **http://\<server-ip\>:8080** after the daemon starts.

| Tab | Description |
|-----|-------------|
| Config | Sample rate, PTP domain, network interface |
| PTP | Clock sync status (`unlocked` → `locked`) |
| Sources | TX streams — send audio to the network |
| Sinks | RX streams — receive audio from the network |
| Browser | Auto-discovered SAP/mDNS sources |

## Managing the service

```bash
systemctl status  aes67-daemon       # check status
systemctl restart aes67-daemon       # restart
journalctl -f -u  aes67-daemon       # live logs
bash aes67-status.sh                 # full diagnostic
```

## After a kernel upgrade

The kernel module must be recompiled for the new kernel:

```bash
sudo /usr/local/sbin/aes67-rebuild-lkm
```

---

## Dante interoperability

AES67 allows Linux ↔ Dante audio when AES67 mode is enabled on the Dante device.

**Steps:**
1. In Dante Controller → Device View → **AES67 Config** → Enable AES67 Mode
2. In Dante Controller → Device View → Transmit tab → create an **AES67 multicast flow**
3. In the daemon Web UI → **Browser** tab → the Dante stream appears automatically via SAP
4. Web UI → **Sinks** tab → **+** → select the Dante stream → audio arrives on `plughw:RAVENNA`

**Dante requirements:**
- Brooklyn II, Broadway or HC chipset with firmware ≥ 4.2.x
- Dante Virtual Soundcard **does not** support AES67
- Sample rate is fixed at **48 kHz** in AES67 mode

---

## PTP clock synchronisation

The driver is a **PTP slave** — it requires a PTP master on the network.

- **Hardware (recommended):** Merging Horus/Hapi/Anubis, Dante device with AES67 enabled
- **Software (testing only):** `sudo ptp4l -i enp0s25 -m --masterOnly 1`
- **Verify:** Web UI → PTP tab → status should change to `locked`

---

## Configuration — `/etc/aes67/daemon.conf`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `interface_name` | auto-detected | Ethernet interface (e.g. `enp0s25`) |
| `sample_rate` | `48000` | Global sample rate |
| `tic_frame_size_at_1fs` | `48` | Packet size: 48 = 1ms @ 48kHz |
| `ptp_domain` | `0` | PTP domain (0 = AES67 standard) |
| `http_port` | `8080` | Web UI port |
| `playout_delay` | `0` | RX playout delay in samples — increase if glitching |

After editing, restart: `systemctl restart aes67-daemon`

---

## Distro-specific notes

### Debian 13
- PulseAudio is disabled (direct conflict with the RAVENNA ALSA device)

### Ubuntu 24.04 / 26.04
- PipeWire + WirePlumber remain active
- WirePlumber is configured to **ignore** `hw:RAVENNA` — the daemon manages it directly via netlink
- AppArmor profile is created automatically
- After your first login, restart WirePlumber if needed: `systemctl --user restart wireplumber`

---

## Troubleshooting

### RAVENNA device not visible in `aplay -l`
```bash
lsmod | grep Merging          # is the module loaded?
dmesg | grep -i ravenna       # any kernel errors?
systemctl status aes67-daemon # is the daemon running?
```

### PTP stays `unlocked`
```bash
# Check for PTP master traffic on the network
tcpdump -i enp0s25 'port 319 or port 320' -c 5

# If no packets — no PTP master present
# Start a software master for testing:
sudo ptp4l -i enp0s25 -m --masterOnly 1
```

### Audio glitches / xruns
```bash
# Increase playout_delay in /etc/aes67/daemon.conf
# Try: 0 → 48 → 96 → 192 (samples)
systemctl restart aes67-daemon

# Disable CPU frequency scaling
sudo cpupower frequency-set -g performance
```

### Ubuntu: WirePlumber captures RAVENNA
```bash
systemctl --user restart wireplumber
cat /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf
```

---

## Files installed

```
/usr/local/bin/aes67daemon
/usr/local/sbin/aes67-rebuild-lkm
/etc/aes67/daemon.conf
/var/lib/aes67/status.json
/etc/asound.conf
/etc/systemd/system/aes67-lkm.service
/etc/systemd/system/aes67-daemon.service
/etc/modules-load.d/aes67.conf
/etc/sysctl.d/99-aes67-rt.conf
/lib/modules/<kernel>/kernel/sound/drivers/MergingRavennaALSA.ko
/opt/aes67/ravenna-alsa-lkm/       (LKM source — needed for rebuild)
/opt/aes67/aes67-linux-daemon/     (daemon source + compiled WebUI)
```

---

## Licenses

| Component | License |
|-----------|---------|
| `install-aes67.sh`, `uninstall.sh`, `aes67-status.sh` | MIT |
| `MergingRavennaALSA.ko` | GNU GPL v2 — Merging Technologies |
| `aes67-linux-daemon` + WebUI | GNU GPL v2 — bondagit |

## Credits

- [bondagit/aes67-linux-daemon](https://github.com/bondagit/aes67-linux-daemon) — daemon and WebUI
- [bondagit/ravenna-alsa-lkm](https://github.com/bondagit/ravenna-alsa-lkm) — patched kernel module
- [Merging Technologies](https://www.merging.com/products/alsa_ravenna_aes67_driver) — original RAVENNA ALSA driver
- [yhirose/cpp-httplib](https://github.com/yhirose/cpp-httplib) — HTTP library
