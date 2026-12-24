#!/bin/bash
# 卸载 UWE5621DS DKMS 驱动 (固件保留, 如需删除见 README)
set -uo pipefail
[ "$(id -u)" = 0 ] || { echo "请用 sudo 运行" >&2; exit 1; }
modprobe -r sprdbt_tty 2>/dev/null || true
modprobe -r sprdwl_ng 2>/dev/null || true
modprobe -r uwe5621_bsp_sdio 2>/dev/null || true
dkms remove -m uwe5621ds -v 1.0 --all 2>/dev/null || true
rm -rf /usr/src/uwe5621ds-1.0
rm -f /etc/modules-load.d/uwe5621ds.conf
depmod -a "$(uname -r)"
echo "已卸载驱动模块与自加载配置; /lib/firmware 下固件未动。"
