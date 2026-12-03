# Avisos de licença e créditos

O diretório `driver/` contém o driver Wi-Fi `ssv6051`, originalmente da
iComm Semiconductor / South Silicon Valley Microelectronics, integrado ao kernel
Armbian por Paolo Sabatino no patch `wifi-driver-ssv6051.patch` do repositório
[`armbian/build`](https://github.com/armbian/build) (caminho
`patch/kernel/archive/rockchip-6.18/patches.armbian/`).

Os arquivos do driver mantêm seus cabeçalhos originais. O driver é
**dual-licensed BSD/GPL**; este repositório o redistribui sob **GPL-2.0**
(compatível com o uso como módulo do kernel Linux).

A correção em `patch/ssv6051-dma-fix.patch` (buffer `kmalloc` para a escrita de
registro via SDIO CMD53) e a documentação foram produzidas neste repositório e
seguem a mesma licença GPL-2.0.

Sem qualquer garantia. Teste em hardware próprio antes de usar em produção.
