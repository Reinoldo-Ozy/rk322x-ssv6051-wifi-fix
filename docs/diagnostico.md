# Diagnóstico (como chegamos ao fix)

Ambiente: Leelbox RK3228A (`rk322x-box`), Armbian `26.11.0-trunk.156` (trixie),
kernel `6.18.66-current-rockchip`, SDIO `3030:3030` (SSV6051P), eMMC 7.4 GB.

## 1. Sintoma e primeiras checagens

- `wlan0` existia, mas `ip link set wlan0 up` dava
  `RTNETLINK answers: Operation not permitted`.
- `rfkill` não estava instalado; pelo sysfs, `soft=0 hard=0` — não era rfkill.
- O driver carregava e o PHY interno era reconhecido
  (`rk_gmac-dwmac ... driver [Rockchip integrated EPHY]`), então o defeito era
  no Wi-Fi.

## 2. dmesg

```
ssv6200: MAC address from Software MAC mode[2]
ssv6200: Chip identity from efuse: 00000000
ssv6200: Using SSV6051Q setting
ssv6200: Crystal frequency: 24 Mhz
ssv6200: Using LDO voltage regulator
ssv6200: Unexpected register value
WARNING: ... ssv6xxx_dev_probe ...
```

No `up`:

```
ssv6200: Failed to allocate packet buffer of 904 bytes in 0 type.
ssv6200: opps allocate pbuf error
ssv6200: Failed to initialize mac, ret=1
```

Depois de corrigir o `SMAC_REG_CONFIRM` (que abortava por bits read-only), o
erro mudou para:

```
ssv6200: firmware upload complete (wrote 80 blocks, verified 0 blocks)
ssv6200: firmware checksum mismatch, local=0xd0000, sram=0x0
ssv6200: Firmware version not mapping 0
ssv6200: Failed to initialize mac, ret=-1
```

## 3. Instrumentação

O driver foi recompilado com prints em `ssv6xxx_pbuf_alloc`,
`ssv6xxx_sdio_read_parameter` e no teste do registro dummy. Observações:

- `ioport_data=0x10000`, `ioport_reg=0x10020` (lidos do chip, corretos).
- chip id lido corretamente (`RSV6200A0-201311`) — leitura funciona.
- registro dummy: escrevia `0xEAAAAAAA`, lia `0xAAAAAAAA` (bit 30 perdido).
- `pbuf_alloc`: sempre `0x80000000` (ou `0` no boot limpo) — alocações iguais.
- escritas de PHY/firmware não pegavam.

## 4. Conclusão

Leitura = CMD52 (`sdio_readl`, sem DMA) → funciona.
Escrita = CMD53 (`sdio_memcpy_toio`) com buffer na pilha → falha no 6.18, porque
CMD53 usa DMA e buffer de pilha não é válido.

Referência: o driver `ssv6x5x` mais novo tem a opção
`CONFIG_MMC_DISALLOW_STACK` e usa `glue->wreg_data` (buffer pré-alocado) para as
mesmas escritas de 8 bytes — exatamente o sintoma.

## 5. Fix

```diff
-    u32 data[2];
+    u32 *data;
 ...
-    sdio_claim_host(func);
+    data = kmalloc(8, GFP_KERNEL);
+    if (!data)
+        return -ENOMEM;
     data[0] = addr;
     data[1] = buf;
-    ret = sdio_memcpy_toio(func, glue->ioport_reg, data, sizeof(data));
+    sdio_claim_host(func);
+    ret = sdio_memcpy_toio(func, glue->ioport_reg, data, 8);
     sdio_release_host(func);
+    kfree(data);
```

## 6. Resultado

```
pbuf_alloc -> 0x800c0000, 0x800d0000, 0x800e0000, 0x800f0000
firmware upload complete (wrote 80 blocks, verified 80 blocks)
Firmware version 16380
ip link set wlan0 up -> rc=0
scan: Mixconect_SJB -30 dBm
```

0 WARN, 0 erros de confirmação.

## 7. Caminhos testados que não eram a causa

- Forçar `volt_regulator` DCDC/LDO: sem efeito.
- `ssv6x5x` portado para 6.18 (`Josema1982/ssv6x5x-linux-6.18`): só HAL
  SSV6006C; leu chip id como lixo e não criou netdev — chip é 6051.
- Ajustar block size do SDIO (8/128): sem efeito; o problema era o buffer da
  pilha, não o tamanho do bloco.
