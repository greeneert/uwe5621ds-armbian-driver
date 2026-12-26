#!/bin/bash
# UWE5621DS WiFi driver installer for Armbian / FnOS (Amlogic S905L3 / E900V22E)
# Verified building on Armbian kernel 6.1 and FnOS 6.18.18-trim.
# Usage: sudo ./install.sh [--force-firmware] [--ini wifi_2355b001_1ant.ini]
set -euo pipefail

PKG=uwe5621ds
VER=1.0
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
FW_BASE="https://raw.githubusercontent.com/armbian/firmware/master"
FORCE_FW=0
INI=""  # 默认下载一组候选 ini; 可用 --ini 指定单个
while [ $# -gt 0 ]; do
  case "$1" in
    --force-firmware) FORCE_FW=1 ;;
    --ini) INI="$2"; shift ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
  shift
done

[ "$(id -u)" = 0 ] || { echo "请用 sudo 运行: sudo ./install.sh" >&2; exit 1; }
KVER="$(uname -r)"
echo "内核: $KVER  架构: $(uname -m)"
case "$KVER" in
  6.1.*|6.18.*-trim) ;;
  *) echo "警告: 本驱动已验证 6.1 与飞牛 6.18-trim, 当前是 $KVER, 继续尝试 DKMS 编译。" >&2 ;;
esac

echo "== 安装依赖 (dkms / 内核头文件 / 编译工具) =="
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq || true
apt-get install -y dkms build-essential curl ca-certificates || true
# Armbian 内核头文件包名随镜像而异, 逐个尝试
if [ ! -d "/lib/modules/$KVER/build" ]; then
  for p in "linux-headers-$KVER" linux-headers-current-meson64 \
           linux-headers-edge-meson64 linux-headers-legacy-meson64; do
    apt-get install -y "$p" 2>/dev/null && break || true
  done
fi
[ -d "/lib/modules/$KVER/build" ] || {
  echo "错误: 找不到 /lib/modules/$KVER/build, 请先安装与当前内核匹配的 headers 包。" >&2
  exit 1
}

echo "== 下载固件 (armbian/firmware, 已有文件默认不覆盖) =="
mkdir -p /lib/firmware/uwe5622 /lib/firmware/uwe5621ds
fetch_fw() {  # $1=文件名
  local name="$1" ok=0 d
  for d in uwe5621ds uwe5622; do
    if curl -fsSL --max-time 60 -o "/tmp/$name.tmp" "$FW_BASE/$d/$name"; then
      ok=1; echo "  $name <- armbian/firmware/$d/"; break
    fi
  done
  [ "$ok" = 1 ] || { echo "  警告: $name 下载失败, 请手动放到 /lib/firmware/" >&2; return 1; }
  local dest
  for dest in "/lib/firmware/$name" "/lib/firmware/uwe5622/$name" "/lib/firmware/uwe5621ds/$name"; do
    # 已有 wcnmodem.bin 若是 UWE5622 那套(947120B)必须换掉, 否则 sync 超时
    if [ "$name" = wcnmodem.bin ] && [ -e "$dest" ] && [ "$(stat -c%s "$dest")" = 947120 ]; then
      cp "/tmp/$name.tmp" "$dest"; echo "  替换错误固件 $dest (947120 -> UWE5621DS 版)"
    elif [ -e "$dest" ] && [ "$FORCE_FW" != 1 ]; then
      echo "  保留已有 $dest"
    else
      cp "/tmp/$name.tmp" "$dest"; echo "  安装 $dest"
    fi
  done
  rm -f "/tmp/$name.tmp"
}
fetch_fw wcnmodem.bin || true
fetch_fw nvm.bin || true
if [ -n "$INI" ]; then
  fetch_fw "$INI" || true
else
  # 驱动按 chipid+天线数拼 ini 文件名, 候选都备上 (armbian/firmware uwe5621ds/)
  for f in wifi_56630001_2ant.ini wifi_56630001_3ant.ini \
           wifi_56630000_2ant.ini wifi_56630000_3ant.ini \
           wifi_23550001_2ant.ini wifi_23550001_3ant.ini \
           wifi_2355b001_1ant.ini; do
    fetch_fw "$f" || true
  done
fi

echo "== DKMS 编译安装 =="
rm -rf "/usr/src/$PKG-$VER"
mkdir -p "/usr/src/$PKG-$VER"
tar -C "$SRC_DIR" --exclude=.git -cf - . | tar -xf - -C "/usr/src/$PKG-$VER"
dkms remove -m "$PKG" -v "$VER" --all 2>/dev/null || true
dkms add -m "$PKG" -v "$VER"
dkms install -m "$PKG" -v "$VER" -k "$KVER"
depmod -a "$KVER"

echo "== NetworkManager 加固 (固定 MAC / 关省电, 避免关联失败误报密码错误) =="
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/99-uwe5621ds.conf <<'NMEOF'
[device]
wifi.scan-rand-mac-address=no
[connection]
wifi.mac-address-randomization=1
wifi.powersave=2
NMEOF

echo "== 开机自加载 =="
cat > /etc/modules-load.d/uwe5621ds.conf <<'EOF'
uwe5621_bsp_sdio
sprdwl_ng
sprdbt_tty
EOF

echo "== 立即加载 =="
modprobe uwe5621_bsp_sdio || echo "uwe5621_bsp_sdio 加载失败, 看 dmesg" >&2
sleep 2
modprobe sprdwl_ng || echo "sprdwl_ng 加载失败, 看 dmesg" >&2
modprobe sprdbt_tty || true

echo
echo "DKMS 已注册 AUTOINSTALL: 系统更新换内核后, 只要新内核带 headers,"
echo "DKMS 会自动重编; 若更新后 wlan0 不见, 先确认 headers 已装, 再重跑本脚本。"
echo "完成。请重启一次冷启动加载 (热重载 vendor 驱动状态清不干净), 重启后验证:"
echo "  ls /sys/bus/sdio/devices/   # 应能看到 SDIO 设备"
echo "  ip link                     # 应出现 wlan0"
echo "  dmesg | grep -iE 'uwe|sprd|wcn|sdio' | tail -30"
echo "若 SDIO 设备为空, 是 DTB 未描述 WiFi 的 SDIO/上电时序, 见 README 排查一节。"
