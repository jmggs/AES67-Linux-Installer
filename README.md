# AES67/RAVENNA Driver — Instalador Universal

Driver AES67 profissional para Linux, baseado no kernel module da Merging Technologies
e no daemon open-source `aes67-linux-daemon` (bondagit).

## Distros suportadas

| Distro | Versão | Kernel | Status |
|--------|--------|--------|--------|
| Debian | 13 (Trixie) | 6.12.x | ✅ Testado |
| Ubuntu | 24.04 LTS (Noble Numbat) | 6.8.x | ✅ Suportado |
| Ubuntu | 26.04 LTS (Resolute Raccoon) | 7.0.x | ✅ Suportado |

## Instalação

```bash
# Deteção automática da distro
sudo bash install-aes67.sh

# Especificar interface de rede e sample rate
sudo bash install-aes67.sh --iface enp0s25 --rate 48000
```

---

## Diferenças por distro

### Debian 13
- PulseAudio desativado (conflicto direto com RAVENNA)
- Compilação direta do LKM sem DKMS

### Ubuntu 24.04 / 26.04
- PipeWire mantido — WirePlumber configurado para **ignorar** `hw:RAVENNA`
- O daemon AES67 acede ao dispositivo diretamente via netlink (sem passar pelo PipeWire)
- AppArmor profile criado automaticamente
- JACK funciona ligando-se diretamente a `hw:RAVENNA` (bypass PipeWire)
- rtkit gere as prioridades RT (não precisa de configuração manual)

---

## Utilização

```bash
# Verificar dispositivo ALSA
aplay -l | grep RAVENNA

# Enviar áudio para a rede AES67 (TX)
aplay -D aes67 -r 48000 -f S24_3LE ficheiro.wav
aplay -D plughw:RAVENNA -r 48000 -f S24_3LE -c 2 ficheiro.wav

# Receber áudio da rede AES67 (RX)
arecord -D aes67 -r 48000 -f S24_3LE -c 2 -d 30 gravacao.wav

# JACK (todas as distros)
jackd -d alsa -d hw:RAVENNA -r 48000 -p 48 -n 2

# Ardour / DAW → selecionar "Merging RAVENNA" como dispositivo ALSA
```

## Interface web

Acede a **http://\<ip-do-servidor\>:8080**

| Tab | Função |
|-----|--------|
| Config | Sample rate, PTP domain, interface |
| PTP | Estado de sincronização (locked/unlocked) |
| Sources | Streams TX (enviar para a rede) |
| Sinks | Streams RX (receber da rede) |
| Browser | Descoberta automática SAP/mDNS |

## Gestão

```bash
systemctl status  aes67-daemon       # estado
systemctl restart aes67-daemon       # reiniciar
journalctl -f -u  aes67-daemon       # logs
bash aes67-status.sh                 # diagnóstico completo
```

## Após upgrade do kernel

```bash
sudo /usr/local/sbin/aes67-rebuild-lkm
```

## Interoperabilidade com Dante

1. Dante Controller → Device View → **AES67 Config** → Enable AES67 Mode
2. Dante Controller → Device View → Transmit tab → criar **AES67 multicast flow**
3. WebUI daemon → tab **Browser** → stream Dante aparece automaticamente via SAP
4. WebUI daemon → tab **Sinks** → **+** → selecionar o stream Dante

**Requisitos Dante:**
- Chipset Brooklyn II, Broadway ou HC com firmware ≥ 4.2.x
- Dante Virtual Soundcard **não** suporta AES67
- Sample rate fixo em **48 kHz** no modo AES67

## PTP — Clock

O driver é **PTP slave** — precisa de um master na rede:
- Hardware: Merging Horus/Hapi/Anubis, Dante com AES67
- Software (testes): `sudo ptp4l -i enp0s25 -m --masterOnly 1`
- Verificar: WebUI → tab **PTP** → `locked`

## Configuração — `/etc/aes67/daemon.conf`

| Parâmetro | Valor | Descrição |
|-----------|-------|-----------|
| `interface_name` | `enp0s25` | Interface Ethernet |
| `sample_rate` | `48000` | Sample rate global |
| `tic_frame_size_at_1fs` | `48` | 1ms @ 48kHz |
| `ptp_domain` | `0` | Domínio PTP (0 = AES67 standard) |
| `http_port` | `8080` | Porta da WebUI |
| `playout_delay` | `0` | Delay extra RX (aumentar se glitches) |

## Troubleshooting

### Dispositivo RAVENNA não aparece
```bash
lsmod | grep Merging          # módulo carregado?
dmesg | grep -i ravenna       # erros do kernel?
systemctl status aes67-daemon # daemon a correr?
```

### PTP unlocked
```bash
# Verificar se há PTP master na rede
tcpdump -i enp0s25 'port 319 or port 320' -c 5
# Se não houver pacotes → sem master
sudo ptp4l -i enp0s25 -m --masterOnly 1  # master de teste
```

### Glitches de áudio
```bash
# Aumentar playout_delay em /etc/aes67/daemon.conf
# 0 → 48 → 96 → 192 (amostras)
systemctl restart aes67-daemon
```

### Ubuntu: WirePlumber captura RAVENNA
```bash
systemctl --user restart wireplumber
# Verificar regra:
cat /etc/wireplumber/wireplumber.conf.d/99-aes67-ignore.conf
```

### Após upgrade do kernel
```bash
sudo /usr/local/sbin/aes67-rebuild-lkm
```

## Licenças

| Componente | Licença |
|------------|---------|
| `install-aes67.sh` + scripts | MIT |
| `MergingRavennaALSA.ko` | GNU GPL v2 (Merging Technologies) |
| `aes67-linux-daemon` + WebUI | GNU GPL v2 (bondagit) |

## Referências

- [bondagit/aes67-linux-daemon](https://github.com/bondagit/aes67-linux-daemon)
- [bondagit/ravenna-alsa-lkm](https://github.com/bondagit/ravenna-alsa-lkm)
- [Merging ALSA RAVENNA/AES67 Driver](https://www.merging.com/products/alsa_ravenna_aes67_driver)
- [AES67 Standard](https://www.aes.org/publications/standards/search.cfm?docID=96)
