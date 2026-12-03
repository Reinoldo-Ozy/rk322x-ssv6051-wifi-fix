#!/usr/bin/env bash
set -euo pipefail

if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    echo "Rode com sudo: sudo ./scripts/build-install.sh" >&2
    exit 1
fi

KVER=$(uname -r)
HDR=/lib/modules/$KVER/build
DST=$HDR/drivers/net/wireless/ssv6051
INST=/lib/modules/$KVER/kernel/drivers/net/wireless/ssv6051/ssv6051.ko
CFG=/lib/firmware/ssv6051-wifi.cfg
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

[ -d "$HDR" ] || {
    echo "Headers do kernel nao encontrados: $HDR" >&2
    echo "Armbian: apt install build-essential linux-headers-current-rockchip" >&2
    exit 1
}
command -v make >/dev/null && command -v gcc >/dev/null || {
    echo "Instale build-essential." >&2
    exit 1
}

echo "==> kernel $KVER"
install -d "$DST"
cp -a "$HERE/driver/." "$DST/"

echo "==> compilando"
make -C "$HDR" M=drivers/net/wireless/ssv6051 CONFIG_SSV6051=m modules

echo "==> instalando $INST"
[ -f "$INST" ] && [ ! -f "$INST.orig" ] && cp -a "$INST" "$INST.orig"
install -D -m 644 "$DST/ssv6051.ko" "$INST"
depmod -a

if [ -f "$CFG" ]; then
    [ -f "$CFG.bak" ] || cp -a "$CFG" "$CFG.bak"
    if ! grep -q '^force_chip_identity' "$CFG"; then
        echo 'force_chip_identity = 0x75000000' >> "$CFG"
        echo "==> force_chip_identity = 0x75000000 adicionado em $CFG"
    fi
else
    echo "AVISO: $CFG nao existe (instale armbian-firmware)." >&2
fi

echo "==> recarregando modulo"
modprobe -r ssv6051 2>/dev/null || true
modprobe ssv6051 2>/dev/null || insmod "$INST"
ip link set wlan0 up 2>/dev/null || true

echo
echo "OK. Confira:"
echo "  dmesg | grep -E 'firmware upload|Firmware version'"
echo "  iw dev wlan0 scan | grep SSID"
echo "Para conectar: sudo armbian-config  (Network -> Wireless)"
