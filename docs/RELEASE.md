<!-- 标签：Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203（本文件正文直接作为 Release 说明）-->

# SY910 Armbian 镜像 · Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203

## 这个 Release 是什么

「炫影 SY910」（RK3528，2GB LPDDR4X + 8GB eMMC）从原厂 Android 刷成 Armbian 的**底包系统镜像**。
本仓库只放 Armbian 底包；哨兵查看器、飞书推送、Tailscale、配网 AP 等应用层不在这个包里。

刷入后开箱可用：HDMI 1080p60、WiFi 2.4G/5G、蓝牙、USB 2.0 host（双设备）、USB 3.0 gadget、三颗可用状态灯、硬件解码/编码（Rockchip MPP）。

## 本版变化（相对 v1.0.1-build20261120）

- **DTB 清理为 `fix31`**：`net-red`（gpio4_13）不再暴露成 LED，改为 `gpio-hog` 开机拉高，释放 GM8220S USB HUB；WiFi 红灯仍用 `ir`（gpio4_15），保留 `net-green`/`pwr-green`。
- **5G 补第二个根因**：新增 `/etc/modprobe.d/cfg80211.conf`，固定 `ieee80211_regdom=CN`，避免驱动按世界域 `00` 建扫描表时裁掉 UNII-3（149–165）。
- **WiFi ini 纠正**：镜像内 `wifi_56630001_3ant.ini` 换回 6914 B 原厂版（md5 `d55641cc…`），不再带 6848 B 的 56630000 版。
- **5G 模块更新**：`sprdwl_ng.ko` 换成当前去调试符号版（554,592 B，md5 `4d020128…`）。
- **镜像自检加强**：`check-image.sh` 新增 CN 配置、`TPC_mode = 1`、`gm8220-reset` 三项内容检查；`MANIFEST.md5` 同时校验 `fix31.dtb`。
- **底包边界清理**：删除 `/root/tsf-check.sh`（哨兵部署自检，不属于底包）和 `/root/wifi_56630001_3ant.ini.orig`（6848 B 错版备份）；root 镜像重压，哈希已更新。
- **文档纠偏**：统一 LED 定义、DTB 版本、版本号与两层 SHA256，删除“四颗 LED 全部可用”等旧说法。

## 文件

| 文件 | 大小 | SHA256（压缩包） | SHA256（解压后分区） |
|---|---|---|---|
| `boot.img.gz` | 95 MB | `0a43841565e48165e1ff4b1353a969a4983901348c46e18d0ea5f995510a8385` | `f174f21dca72632a87ea726e3e43f9904a5e4fb42d0d91e681593cfe1deb6d06` |
| `root.img.gz` | 764 MB | `60b712e39451d45a3491a497b8cf8f75db9a5d21ef5d7342e85dbc58a3e4fd80` | `8ead59e6340cb6b8786a7a6b672c5afc131ecd1d5437481bbc9e9276d943013a` |

- `boot.img.gz` 解压 535,822,336 B，写入 LBA **32768**
- `root.img.gz` 解压 **7,096,745,472 B**（= 13,860,831 扇区 × 512），写入 LBA **1081344**

校验：

```bash
# 压缩包
sha256sum boot.img.gz root.img.gz
# 解压流（与分区逐字节一致）
gunzip -c boot.img.gz | sha256sum   # f174f21d…
gunzip -c root.img.gz | wc -c       # 必须是 7096745472
gunzip -c root.img.gz | sha256sum   # 8ead59e6…
```

仓库里的 `MANIFEST.md5`（压缩包/工具/DTB）和 `MANIFEST.sha256`（解压流）可直接核对。

## 系统信息

- **版本标识**：`Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`
  - 基座：Armbian 26.11 trunk（下一个正式版 26.11 的构建快照，非当前稳定版 26.8.3）
  - 内核：`6.12.81-rk35xx-ophub`（ophub 社区维护，非官方 mainline）
  - 机型：`sy910` · 项目迭代：`v1.0.2` · 构建日期：`2026-12-03`
- 发行版：Armbian-unofficial 26.11.0-trunk trixie（Debian 13）
- 内核：`6.12.81-rk35xx-ophub`
- 机型标识：`BOARD=sy910`、`BOARD_NAME="SY910 (RK3528)"`，hostname `sy910`
- 账号：`root` / `1234`
- 默认网络：USB gadget `usb0` = `10.10.10.2/24`（蓝色 3.0 口接电脑，`ssh root@10.10.10.2`，口令 `1234`）
- WiFi 需自行配置：`nmcli device wifi connect "SSID" password "密码"`

## 隐私说明

镜像已做擦除：无 WiFi 配置、无蓝牙配对记录、无 SSH 主机密钥与授权密钥、无 shell 历史、无日志。
主机密钥是**故意不带**的：每台机器首启自己生成，避免所有刷机用户共用同一份私钥。
`usb0` 的静态 IP 配置是刻意保留的（公开可用，不含任何账号信息）。
本版是在已清干净的 v1.0.1 镜像上做文件级更新，并移除了哨兵自检脚本和旧 ini 备份；未引入任何设备侧账号、WiFi 或 Tailscale 身份。

## 已知问题

- 首次启动不需要 `fsck`、也不会扩容：这是完整 ext4 分区镜像，开机正常挂载；但本版做过文件级更新，不再宣称与源设备 `mmcblk0p2` 逐字节相同。
- HDMI 靠内核注入 EDID 固定 1080p60（本板 DDC 线路读不到显示器 EDID），换分辨率改 `armbianEnv.txt`
- 整机无 RJ45 网口（只有 3×USB-A、Type-C 供电、HDMI）；DTB 里两个以太网控制器均为 `disabled`，系统不生成 `eth0`
- Type-C 仅供电，不走数据
- USB 3.0 固定 device 模式，运行时切 host 会掐断 gadget
- 可用状态灯只有三颗：WiFi 红 `ir`、WiFi 白 `net-green`、电源白 `pwr-green`；`pwr-red` 未使用，`net-red` 是 USB HUB 复位脚，碰了会掉两个 USB 2.0 口
- 5G 仍建议确认 `cat /sys/module/cfg80211/parameters/ieee80211_regdom` 为 `CN`；换路由器/换地区后若 149–165 消失，先查这条

## 免责

刷机会清空原厂系统。镜像内含的 `wcnmodem.bin`、`bt_configure_pskey.ini`、WiFi 校准文件版权归 Unisoc / 原厂所有，仅用于个人刷机与研究，请勿商用。变砖风险自负。
