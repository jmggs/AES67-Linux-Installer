# Contributing

Contributions are welcome — especially test reports on different hardware.

## How to contribute

1. Fork the repository
2. Create a branch: `git checkout -b fix/description-of-issue`
3. Make your changes and test on real hardware (not a VM)
4. Open a Pull Request with the full installation output

## Reporting issues

Open an Issue and include:

- Debian/Ubuntu version (`cat /etc/os-release`)
- Kernel version (`uname -r`)
- Hardware (CPU, NIC model)
- Full output of the install script
- Output of `bash aes67-status.sh`

## Testing on other distributions

The script has been tested on Debian 13. Pull Requests for:

- Debian 12 (Bookworm) — kernel 6.1.x
- Ubuntu 22.04 LTS — kernel 5.15.x
- Raspberry Pi OS (Bookworm) — kernel 6.6.x

are very welcome.

## Project structure

```
install-aes67.sh    Main install script (auto-detects distro)
uninstall.sh        Clean removal
aes67-status.sh     Quick diagnostic
README.md           Documentation
CONTRIBUTING.md     This file
LICENSE             MIT license
```

## External dependencies (cloned by the script)

| Repo | Branch/Tag | Purpose |
|------|-----------|---------|
| [bondagit/ravenna-alsa-lkm](https://github.com/bondagit/ravenna-alsa-lkm) | `aes67-daemon` | Kernel module with modern kernel patches |
| [bondagit/aes67-linux-daemon](https://github.com/bondagit/aes67-linux-daemon) | `master` | Daemon + WebUI |
| [yhirose/cpp-httplib](https://github.com/yhirose/cpp-httplib) | `v0.11.4` | HTTP library (header-only, specific version required) |

## Key known constraints

- **cpp-httplib must be v0.11.4** — later versions removed `encode_url` which the daemon uses
- **No DKMS** — the LKM is compiled directly; use `aes67-rebuild-lkm` after kernel upgrades
- **No virtual machines** — the kernel module requires direct hardware access
- **PTP master required** — the driver is PTP slave only; it needs a clock master on the network
