# 与上游 armbian/uwe5622 的差异

上游：https://github.com/armbian/uwe5622
commit `42f2b31c8e10364213c3b284f87e8ae0fe70dd39`（GPL-2.0）

未收录上游的 `reference/`（27 MB 参考补丁）、`workflow_files/`，
以及 `unisocwcn/fw/*.hex` 内嵌固件（约 10.8 MB，见改动 2）；
上游 README 改名为 `UPSTREAM-README.md`。

## 改动

1. **顶层 `Makefile`**：构建 `unisocwcn/` 的条件加入
   `CFG_AML_WIFI_DEVICE_UWE5621` / `CFG_AML_WIFI_DEVICE_UWE5622`。
   上游只在 Allwinner/Rockchip 配置下构建 WCN 核心，Amlogic 开关
   不会触发构建，DKMS 会缺 `uwe5621_bsp_sdio` 模块。

2. **`unisocwcn/Makefile`（Amlogic 分支）**：
   - 注释掉 `CONFIG_WCN_DOWNLOAD_FIRMWARE_FROM_HEX`：上游 Amlogic 变体
     把 `fw/wcnmodem.bin.hex` 内嵌进模块；改为与 Allwinner/Rockchip
     一致，从 `/lib/firmware/wcnmodem.bin` 加载（`request_firmware`）。
   - 注释掉两个 Amlogic 分支的 `driver_dependencies += $(firmware_target)`
     （UWE5622 分支上游未启用 FROM_HEX 却仍依赖该目标，属上游疏漏）。
   - 以上均未经真机验证，固件加载路径按源码 `wcn_boot.c` 推导。

3. **`dkms.conf`**：改为 Amlogic 版——包名 `uwe5621ds`，
   `CFG_AML_WIFI_DEVICE_UWE5621=y`，模块名 `uwe5621_bsp_sdio` /
   `sprdwl_ng` / `sprdbt_tty`。

4. **新增** `install.sh`、`uninstall.sh`、中文 `README.md`、`LICENSE`
   （GPL-2.0 全文）。
5. **Amlogic BSP 兼容垫片**（试编译时发现，主线 6.1 无
   `linux/amlogic/aml_gpio_consumer.h`）：`wcn_boot.c`、`sdiohal_main.c`
   用 `__has_include` 守卫该头文件；`extern_wifi_set_enable`、
   `extern_bt_set_enable`、`wifi_irq_num`、`wifi_irq_trigger_level`、
   `sdio_reinit`、`sdio_clk_always_on`、`sdio_set_max_reqsz` 提供弱符号
   空桩（内核若导出真实符号则优先用真实的，上电时序交给 DT mmc-pwrseq）；
   `mmc_power_restore_host()`（Amlogic BSP API）调用改为注释说明。
   均未经真机验证。

## 试编译记录

2026-12-24：用 kernel.org Linux **6.1.170** 源码（x86_64 defconfig +
CFG80211/WLAN/MMC/BT，`modules_prepare`）以
`CFG_AML_WIFI_DEVICE_UWE5621=y CONFIG_WLAN_UWE5622=m CONFIG_TTY_OVERY_SDIO=m`
编译，三个模块均成功产出：`uwe5621_bsp_sdio.ko`、`sprdwl_ng.ko`、
`sprdbt_tty.ko`（modpost 的 undefined 警告源于未编完整内核、无
Module.symvers，非驱动问题）。本机无 aarch64 交叉编译器，未做 arm64
交叉编译；盒子上 DKMS 会按实际内核原生编译。

2026-12-26：创维 E900V22E（s905l3b）飞牛OS 实机，内核 **6.18.18-trim**
（Debian 12，headers 在 `/usr/src/linux-headers-6.18.18-trim`），以
`CFG_AML_WIFI_DEVICE_UWE5621=y CONFIG_WLAN_UWE5622=m CONFIG_TTY_OVERY_SDIO=m`
原生编译成功，产出 `uwe5621_bsp_sdio.ko`、`sprdwl_ng.ko`、`sprdbt_tty.ko`。
实机状态：SDIO 设备 `mmc0:8800:1` 已枚举（`d0070000.mmc`），DT 含
`sdio-pwrseq`，固件在 `/lib/firmware/uwe5621ds/` 与 `/lib/firmware/uwe5622/`，
系统缺的只是驱动模块。

2026-12-26 实机点亮补记：模块装入
`/lib/modules/6.18.18-trim/updates/dkms/` 并开机自加载后，`wlan0`
出现、能扫描 WiFi（2.4G/5G 均可见，信号正常）。踩过的坑：
1. 变体必须是 `CFG_AML_WIFI_DEVICE_UWE5621=y`（带
   `CONFIG_SDIO_INBAND_INT`）。UWE5622 变体走 GPIO 中断，DT 无中断
   GPIO 时 `irq num:-1, probe -22`。
2. 固件必须是 UWE5621DS 那套 `wcnmodem.bin`（813056 字节，驱动实际
   从 `/lib/firmware/uwe5622/wcnmodem.bin` 读，把 813056 版放该路径）。
   947120 字节的 UWE5622 固件能下载、CP sync 能过，但
   `get_cp2_version` 与 `WIFI_CMD_SYNC_VERSION` 超时。
3. ini 按天线数自动选，本机为 `wifi_56630001_3ant.ini`
   （日志 `get_board_ant_num [three_ant]`）。
4. 每次测试冷启动；热重载报 `Driver 'sdiohal' is already registered`。

2026-12-26 5G 实测补记：2.4G 连接成功（WPA2-PSK，信号 -24dBm，
单流 NSS1）。5G（小米路由器与手机热点均试，WPA2-PSK CCMP ch40）
关联失败：NM associating 后断开，`sprdwl_report_connection failed
status code:1`，wpa_supplicant 报 ASSOC-REJECT status_code=1。
已排除：随机 MAC、省电、PMF、key-mgmt、2ant/3ant ini、regdomain、
disable_vht/disable_ht40。disable_ht=1 时能 Associated，但收不到
EAPOL 握手、本地断开重连。结论：当前固件/驱动组合 5G 数据通路
未通，先用 2.4G 或有线；5G 待固件/ini 校准层面解决。

2026-12-26 5G 解决：换用 ophub unifreq/linux-6.18.y
`drivers/net/wireless/uwe5622` 源码（与 armbian/uwe5622 有差异，
固件路径 `/lib/firmware/uwe5621ds/`），仅把 cfg80211 兼容阈值
`KERNEL_VERSION(6,18,0)` 改为 `(7,1,0)` 以适配飞牛 trim 内核的
cfg80211 API，`CFG_AML_WIFI_DEVICE_UWE5621=y` 编译替换后冷启动，
5G 连接成功（VHT80，NSS2，tx 351 MBit/s，信号 -38dBm）。
本仓库源码已同步为 ophub 版 + 该兼容改动。
