# UWE5621DS WiFi 驱动（Armbian / 飞牛OS / Amlogic S905L3）

紫光（Unisoc/Spreadtrum）UWE5621DS 无线芯片的 Linux 内核驱动，DKMS 形式，
针对 Amlogic S905L3(B) 盒子（如创维 E900V22E / E900V22C_S905L3(B)）。
已验证可编译的内核：Armbian Linux **6.1** 系列，以及飞牛OS（FnOS）
**6.18.18-trim**（2026-12-26 在 E900V22E 实机验证：编译、安装、开机
自加载后 `wlan0` 出现并能扫描到周围 WiFi，2.4G/5G 均可见）。
安装后生成三个模块：

- `uwe5621_bsp_sdio` —— WCN 核心（SDIO）
- `sprdwl_ng` —— WiFi 驱动（cfg80211）
- `sprdbt_tty` —— 蓝牙 TTY

> ✅ **已真机验证**（E900V22E + 飞牛OS 6.18.18-trim，2026-12-26）：
> 关键点是变体必须用 `CFG_AML_WIFI_DEVICE_UWE5621=y`（带 SDIO 带内
> 中断），固件必须用 UWE5621DS 那套 `wcnmodem.bin`（813056 字节，
> chipid 0x56630001）；用 UWE5622 变体或 947120 字节固件都会
> `WIFI_CMD_SYNC_VERSION` 超时、不出 wlan0。装完请重启冷启动加载，
> 不要热重载（vendor 驱动重载会报 sdiohal already registered）。

## 安装

在盒子的 Armbian 或飞牛OS 里执行（需要有线网络或已联网）：

```bash
git clone https://github.com/greeneert/uwe5621ds-armbian-driver.git
cd uwe5621ds-armbian-driver
sudo bash install.sh
```

`install.sh` 会依次：

1. 安装 `dkms`、编译工具与当前内核的 headers（找不到 headers 会报错停下）；
2. 从 [armbian/firmware](https://github.com/armbian/firmware) 下载固件
   `wcnmodem.bin`、`nvm.bin`（如有）与一组候选 `wifi_*.ini`，
   放到 `/lib/firmware/` 及 `uwe5622/`、`uwe5621ds/` 子目录；
   **已有固件默认不覆盖**（加 `--force-firmware` 才覆盖）；
3. 用 DKMS 按当前运行内核编译安装三个模块（内核升级后自动重编）；
4. 写开机自加载配置 `/etc/modules-load.d/uwe5621ds.conf` 并立即加载。

指定单个 ini：`sudo bash install.sh --ini wifi_56630001_2ant.ini`
（驱动实际按 chipid + 天线数拼文件名，默认下载候选组就是为了覆盖这点。）

## 验证

```bash
ls /sys/bus/sdio/devices/          # 应能看到 SDIO 设备
ip link                            # 应出现 wlan0
dmesg | grep -iE 'uwe|sprd|wcn|sdio' | tail -30
nmcli device wifi list             # 扫 AP（装了 NetworkManager 时）
```

## 排查

DKMS 只提供模块，**设备树（DTB）必须已经描述这颗芯片**：SDIO 控制器节点、
给芯片上电/复位的 `mmc-pwrseq`（wifi_en 等 GPIO 时序）。驱动本身不解析
`uwe-bsp` 节点（Amlogic 变体未启用 `CONFIG_WCN_PARSE_DTS`）。

- `ls /sys/bus/sdio/devices/` **为空** → 芯片没枚举，是 DTB 的 SDIO 节点/
  电压/上电时序问题，装驱动解决不了，要改 DTB（可对照同为 gxl+UWE5621DS
  的 cm211/m302a 构建的 DTB）。
- SDIO 有设备但没有 `wlan0` → 看 `dmesg` 里固件加载是否失败，
  确认 `/lib/firmware/wcnmodem.bin` 存在；ini 文件名与 dmesg 里报的是否一致。
- 模块加载报 `Invalid module format` → headers 与运行内核不匹配，
  装对 headers 后 `sudo dkms install -m uwe5621ds -v 1.0 -k $(uname -r) --force`。

## 备选变体

默认用 `CFG_AML_WIFI_DEVICE_UWE5621=y`（带 SDIO 带内中断、BT 唤醒主机）。
若加载后异常，可改 `dkms.conf` 里 `MAKE[0]` 为
`CFG_AML_WIFI_DEVICE_UWE5622=y`（无带内中断/BT 唤醒，模块名不变）后重装。

## 卸载

```bash
sudo bash uninstall.sh
```

只卸模块与自加载配置，不动 `/lib/firmware` 里的固件。

## 来源与许可

- 驱动源码来自 [armbian/uwe5622](https://github.com/armbian/uwe5622)
  （commit `42f2b31c8e10364213c3b284f87e8ae0fe70dd39`），GPL-2.0，
  原始说明见 `UPSTREAM-README.md`，许可证见 `LICENSE`。
- 本仓库的改动见 `PATCHES.md`：顶层 Makefile 接入 Amlogic 变体、
  固件改走 `/lib/firmware` 加载（不再内嵌 hex）、Amlogic 版 `dkms.conf`、
  安装/卸载脚本。
- 固件二进制**不在本仓库内**，安装时从 armbian/firmware 下载，
  其许可归原厂商/该仓库所有。

## 飞牛OS 实机验证（2026-12-26, E900V22E）

- 内核 6.18.18-trim，2.4G/5G 均可连，5G VHT80 双流，冷启动自动连 5G，
  拔网线独立工作。
- 源码为 ophub unifreq/linux-6.18.y 的 uwe5622 驱动（armbian/uwe5622 版
  5G 关联失败），cfg80211 兼容阈值已适配 trim 内核 API。
- 固件必须 UWE5621DS 版 wcnmodem.bin（813056 字节，放
  /lib/firmware/uwe5621ds/），947120 字节的 UWE5622 版会导致同步超时，
  install.sh 会自动替换。
- 系统更新后：DKMS AUTOINSTALL 会在新内核 headers 就绪时自动重编；
  若 wlan0 不见，先装新内核 headers 再重跑 `sudo bash install.sh` 并重启。
