# rk322x-ssv6051-wifi-fix

Correção do Wi-Fi **SSV6051P** (SDIO `3030:3030`) em TV boxes **Rockchip RK322x**
com **Armbian / kernel 6.18**.

Testado em: Leelbox RK3228A (`rk322x-box`), 2 GB, Armbian `26.11.0-trunk.156`
(trixie), kernel `6.18.66-current-rockchip`.

## Sintoma

O driver `ssv6051` carrega, cria `wlan0`, mas o Wi-Fi não sobe:

```
# ip link set wlan0 up
RTNETLINK answers: Operation not permitted

# dmesg
ssv6200: Failed to allocate packet buffer of 904 bytes in 0 type.
ssv6200: opps allocate pbuf error
ssv6200: firmware upload complete (wrote 80 blocks, verified 0 blocks)
ssv6200: firmware checksum mismatch, local=0xd0000, sram=0x0
ssv6200: Firmware version not mapping 0
ssv6200: Failed to initialize mac, ret=-1
```

`rfkill` **não** é a causa (`soft=0 hard=0`). O erro muda de `RF-kill` para
`Operation not permitted` quando o rfkill é liberado — a falha real é no driver.

## Causa raiz

Em `hwif/sdio/sdio.c`, a escrita de registro (`ssv6xxx_sdio_write_reg`) monta os
8 bytes `{endereço, valor}` num buffer **na pilha** (`u32 data[2]`) e envia por
`sdio_memcpy_toio()` (CMD53).

No kernel 6.18 o CMD53 usa **DMA**, e buffer de pilha não é memória válida para
DMA. As escritas de registro falham silenciosamente:

- o alocador de buffers (`ADR_WR_ALC`) devolve sempre o mesmo endereço (ou 0);
- a tabela PHY não grava;
- o upload de firmware vai para o SRAM errado / não é aceito.

As **leituras** usam CMD52 (`sdio_readl`), que não usa DMA — por isso o chip id
era lido corretamente e o diagnóstico enganava.

## Fix

Alocar os 8 bytes com `kmalloc(8, GFP_KERNEL)` antes do `sdio_memcpy_toio()` e
liberar com `kfree()` depois. É o patch
[`patch/ssv6051-dma-fix.patch`](patch/ssv6051-dma-fix.patch) (1 hunk).

O driver novo `ssv6x5x` já faz isso quando compilado com
`CONFIG_MMC_DISALLOW_STACK` (`glue->wreg_data`); o `ssv6051` do Armbian não.

## Como aplicar

Requisitos: `build-essential` e os headers do kernel em uso.

```bash
# Armbian (kernel current-rockchip)
sudo apt install build-essential linux-headers-current-rockchip

git clone https://github.com/Reinoldo-Ozy/rk322x-ssv6051-wifi-fix
cd rk322x-ssv6051-wifi-fix
sudo ./scripts/build-install.sh
```

O script:

1. copia `driver/` para `/usr/src/linux-headers-$(uname -r)/drivers/net/wireless/ssv6051/`;
2. compila o módulo e instala em `/lib/modules/$(uname -r)/kernel/drivers/net/wireless/ssv6051/`
   (backup do `.ko` original em `.ko.orig`);
3. roda `depmod`;
4. se `/lib/firmware/ssv6051-wifi.cfg` existir e não tiver
   `force_chip_identity`, adiciona `force_chip_identity = 0x75000000` (SSV6051P);
5. recarrega o `ssv6051` e dá `ip link set wlan0 up`.

## Verificação

```bash
sudo ip link set wlan0 up; echo rc=$?
dmesg | grep -E 'firmware upload|Firmware version'
iw dev wlan0 scan | grep -E 'SSID|signal'
```

Esperado:

```
firmware upload complete (wrote 80 blocks, verified 80 blocks)
Firmware version 16380
rc=0
```

## Conectar

```bash
sudo armbian-config        # Network -> Wireless -> wlan0 -> SSID/senha
```

ou manualmente:

```bash
wpa_passphrase "SEU_SSID" | sudo tee /etc/wpa_supplicant/wpa_supplicant-wlan0.conf
sudo systemctl enable --now wpa_supplicant@wlan0
sudo iw dev wlan0 link
ip -4 addr show wlan0
```

## Por que forçar `SSV6051P`

O efuse deste lote lê `00000000`; o driver então escolhe a variante **6051Q**.
Forçar `0x75000000` (SSV6051P) faz a calibração de RF correta. O `volt_regulator`
e `xtal_clock` do cfg padrão do Armbian (`1` e `24`) já estão certos.

## Atualizações de kernel

O `.ko` é específico do kernel (`vermagic`). Depois de um upgrade de kernel,
rode `./scripts/build-install.sh` de novo — o kernel novo substitui
`/lib/modules/<versão>` e o módulo do distro volta com o bug.
(A ideia futura é empacotar via DKMS.)

## Notas

- O driver `ssv6x5x` (port 6.18 do `Josema1982/ssv6x5x-linux-6.18`) só traz HAL
  **SSV6006C**; não serve para este chip (SSV6051P).
- A checagem `SMAC_REG_CONFIRM` original aborta a init em registradores com bits
  read-only. Com a escrita corrigida todas as confirmações passam — não é
  preciso desativá-la.
- Wi-Fi é 2.4 GHz 1x1, sem Bluetooth (SSV6051).

## Créditos

- Driver vendor: iComm Semiconductor / South Silicon Valley (`ssv6051`).
- Integração ao kernel Armbian: Paolo Sabatino (`wifi-driver-ssv6051.patch`).
- Diagnóstico e fix de DMA: este repositório.

## Licença

GPL-2.0. O driver é dual BSD/GPL; veja [NOTICE.md](NOTICE.md).
