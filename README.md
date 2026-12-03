# 炫影 SY910 → Armbian（RK3528）

> 当前版本：`Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`
>
> 仓库边界：这里只放 Armbian 底包（内核、DTB、驱动、固件、LED、HDMI、SSH 等 OS 层）。哨兵查看器、飞书推送、Tailscale、配网 AP 等应用层改动不在本仓库。

把中国移动定制的「炫影 SY910」智慧小盒（瑞芯微 RK3528）刷成 Armbian，做成一台可编程、可远程维护的 Linux 小主机。

它天然具备两类 USB 能力：蓝色 USB 3.0 口可作 **gadget**（伪装成 U 盘或网卡接入主机），两个 USB 2.0 口作 **host**（挂 U 盘、网卡等外设），两者可同时工作。

> **状态**：WiFi 2.4G/5G、蓝牙配对与连接、USB 2.0 host（双设备并行）、USB 3.0 gadget、三颗状态灯、HDMI 1080p、硬件解码/编码（MPP）均已实测可用。
>
> **接口限制**：本机没有 RJ45 网口，也没有 TF 卡槽；三面接口只有 3×USB-A、Type-C（仅供电）和 HDMI。联网只能靠板载 WiFi 或 USB 网卡。

![SY910 串口控制台登录后的系统状态](docs/images/serial-console.png)

*串口控制台（`ttyS0`，115200 8N1）登录后的画面。图中 IP 地址已隐去。*

## 目录

1. [快速开始](#快速开始)
2. [镜像与校验](#镜像与校验)
3. [硬件规格](#硬件规格)
4. [系统能力](#系统能力)
5. [已修复问题](#已修复问题)
6. [已知问题](#已知问题)
7. [仓库结构](#仓库结构)
8. [许可与免责](#许可与免责)

## 快速开始

### 1. 准备

- macOS 或 Linux。Windows 请用 Rockchip 官方 `RKDevTool`，步骤等价，只是把命令换成 GUI。
- 从本仓库 Release 页面下载 `boot.img.gz`、`root.img.gz`，放进 `images/`。仓库仍为私有时，先 `gh auth login`：

```bash
gh release download "Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203" \
  -p "*.img.gz" -D images
```

- Apple Silicon 需要 Rosetta 2（`rkdeveloptool` 是 x86_64 二进制）：

```bash
softwareupdate --install-rosetta
```

### 2. 进入 Maskrom

盒子 eMMC 里有原厂系统，必须先进 **Maskrom** 才能覆盖：

1. 拔掉电源。
2. 用镊子短接主板背面两个圆形焊盘；Maskrom 触点位置见 [docs/刷机指南.md](docs/刷机指南.md)。
3. 保持短接，同时插上电源。USB 线接蓝色 3.0 口，另一端接电脑。
4. 短接保持 1~2 秒后松开。
5. 此时盒子处于 Maskrom，屏幕无显示；电脑上 `rkdeveloptool ld` 能看到设备。

### 3. 校验镜像

先校验，再刷入。在仓库根目录执行：

```bash
bash check-image.sh
```

脚本会检查 gzip 流完整性、分区长度、ext4 结构、关键内容、隐私残留和 `MANIFEST`，返回 0 才继续。

也可以手工核对：

```bash
md5sum -c MANIFEST.md5                    # 压缩包 md5
gunzip -c images/root.img.gz | wc -c      # 必须是 7096745472
gunzip -c images/root.img.gz | sha256sum  # 与 MANIFEST.sha256 一致
```

更细的分层校验判据见 [docs/镜像校验.md](docs/镜像校验.md)。

### 4. 刷入

```bash
./flash.sh
```

脚本会自动等待 Maskrom、下载 loader、写 boot（LBA 32768）、写 rootfs（LBA 1081344），最后复位设备。

### 5. 首次启动

- 首次开机不需要 fsck，也不会扩容；镜像就是完整 rootfs 分区，正常挂载后通常 1 分钟内到登录界面。
- 默认账号：`root` / `1234`。**首次登录后立即执行 `passwd` 修改。**
- 默认网络：USB gadget `usb0` = `10.10.10.2/24`。用一根 USB 线接蓝色 3.0 口到电脑，即可 `ssh root@10.10.10.2`。
- WiFi 需要在首次开机后自行配置：

```bash
nmcli device wifi list
nmcli device wifi connect "你的SSID" password "你的密码"
```

## 镜像与校验

**版本标识**：`Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`

| 文件 | 压缩后 | 解压后 | 写入 LBA |
|---|---|---|---|
| `boot.img.gz` | 95 MB | 535,822,336 B | 32768 |
| `root.img.gz` | 764 MB | 7,096,745,472 B | 1081344 |

v1.0.2 是在已清理的 v1.0.1 镜像上做文件级更新后重压的**完整分区镜像**，不再宣称与源设备分区逐字节相同。校验以 `MANIFEST.md5`、`MANIFEST.sha256` 和 `check-image.sh` 为准；完整 SHA256 见 [docs/RELEASE.md](docs/RELEASE.md)。

## 硬件规格

| 项目 | 规格 |
|---|---|
| SoC | Rockchip RK3528（4×Cortex-A53） |
| 内存 / 存储 | 2GB LPDDR4X / 8GB eMMC |
| 板号 | `RK3528_LPDDR4X` / `JJW7.820.10197054` / `2024-03-28-V2` |
| 无线 | Unisoc UWE5621DS（WiFi 2.4G/5G + BT，SDIO 一体） |
| USB | 蓝色 USB-A 3.0 ×1（device/gadget）<br>USB-A 2.0 ×2（经 GM8220S HUB，host） |
| 其它 | Type-C（仅供电，不走数据）、HDMI、无 TF 卡槽 |
| 调试口 | 板载 4 孔 UART 排针，**G-T-R-V**（115200 8N1），详见 [docs/刷机指南.md](docs/刷机指南.md#12-串口调试口) |

## 系统能力

### 系统与分区

- Armbian-unofficial 26.11.0-trunk trixie（Debian 13），内核 `6.12.81-rk35xx-ophub`（aarch64）。
- `mmcblk0p1` boot：512MB，起始 LBA **32768**。
- `mmcblk0p2` rootfs：7GB，起始 LBA **1081344**，写入的是完整分区镜像。

### 网络

- 板载 WiFi 支持 2.4GHz 与 5GHz；5GHz 的 149–165 信道已通过 `cfg80211` 固定 `CN` 解开。
- 蓝牙支持配对与连接，无屏幕设备由常驻 `bt-agent` 处理配对。
- USB gadget 网卡固定为 `usb0` / `10.10.10.2/24`，用于首次免 WiFi 登录。
- 没有 RJ45；需要有线网络时使用 USB 网卡。

### USB

- 蓝色 3.0 口：固定 `dr_mode="peripheral"`，作 gadget 使用；切 host 会掐断 gadget，必须重启恢复。
- 两个 2.0 口：经 GM8220S HUB，可同时挂两个设备。
- HUB 复位脚是 `gpio4_13`（`net-red`），不是状态灯；v1.0.2 用 `gpio-hog` 在开机时拉高释放复位。

### 状态灯

| 灯 | 颜色 | GPIO | 说明 |
|---|---|---|---|
| WiFi | 白 | `net-green` / gpio4_16 | WiFi 已连接 |
| WiFi | 红 | `ir` / gpio4_15 | WiFi 未连接或配网中 |
| 电源 | 白 | `pwr-green` / gpio4_17 | 电源指示 |
| `net-red` | — | gpio4_13 | **不是灯**，是 GM8220S HUB 复位 |

### 显示与媒体

- HDMI 输出 1920×1080p60；本板 DDC 读不到显示器 EDID，内核固定注入 `edid/1920x1080.bin`。
- 硬件编解码走 Rockchip MPP 厂商栈（`/dev/mpp_service`），没有 `/dev/video*` 是正常的。
- 720p 实测：HEVC 解码 795fps、H.264 解码 92.9fps、HEVC 编码 106.7fps、H.264 编码 98.6fps。

## 已修复问题

| 类别 | 问题 | 修复 |
|---|---|---|
| WiFi | 上游 `wcnmodem.bin` 与 UWE5621DS 不符，一连接就打挂芯片 | 换用原厂固件 |
| WiFi | 5GHz 连接必崩：驱动把 `channel=0` 传给固件，射频层断言自毁 | 打补丁反查信道并禁止 0 |
| WiFi | 5GHz 149–165 扫描不到：`cfg80211` 以世界域 `00` 初始化 | 固定 `ieee80211_regdom=CN` |
| 蓝牙 | 初始化失败：内核下发含 Park 位的 Link Policy 被控制器拒绝 | 修改 pskey 特性位 |
| 蓝牙 | 无屏幕设备缺配对代理，无法配对 | 常驻 `bt-agent` |
| USB | 两个 2.0 口零枚举：HUB 复位脚被误当 LED 且默认拉低 | 开机释放 HUB 复位 |
| LED | `net-red` 被误当成状态灯 | fix31 只保留 `ir` / `net-green` / `pwr-green` |
| LED | 轮询脚本常驻且抖动 | 改为 NetworkManager dispatcher + 30 秒复检定时器 |
| HDMI | 无输出：DT 同一节点重复写 `disabled`，FDT 取第一条 | 清理重复属性，VOP/HDMI 上线 |
| HDMI | 只有 720×576：DDC 线路读不到 EDID | 注入 `edid/1920x1080.bin`，固定 1080p60 |
| 串口 | `sdiohal_cp_sleep_wakeup entry` 刷屏 | 重编 `uwe5622_bsp_sdio` 并去掉调试打印 |
| 存储 | 日志把 eMMC 写爆 | `/var/log` 走 zram + `disk-guard` 定时兜底 |
| 网络 | NetworkManager 不接管 `wlan0` | 开机自愈服务 |
| SSH | 首启没有主机密钥，sshd 起不来 | `ssh-host-keys.service` 在 sshd 前执行 `ssh-keygen -A` |
| 媒体 | 硬件编解码不可用 | 内核 MPP 栈 + 镜像内 `librockchip_mpp` |

每一项的技术细节见 [docs/改造记录.md](docs/改造记录.md)。

## 已知问题

| 类别 | 项目 | 状态 | 说明 |
|---|---|---|---|
| 显示 | HDMI 分辨率 | 已解决 | 固定 1080p60；要改分辨率，改 `armbianEnv.txt` 的 `edid_firmware`，`/lib/firmware/edid/` 下有其他分辨率 |
| 媒体 | 硬件编解码 | 可用 | 走 MPP 厂商栈，没有 `/dev/video*` 是正常的 |
| 网络 | 以太网 | 无此接口 | SoC 的两个以太网控制器在本机 DTB 中均为 `disabled`，不生成 `eth0` |
| 网络 | 5GHz 连接 | 已修复 | 两个根因：`channel=0` 下发固件、`ieee80211_regdom=00` 裁掉 UNII-3；已打补丁并固定 `CN` |
| 网络 | 路由器里的设备名 | 缓存问题 | 设备 `hostname` 已是 `sy910`；若路由器仍显示 `android`，删除旧 DHCP 租约后重连 |
| 接口 | Type-C | 只能供电 | D+/D- 未引出，不参与数据 |
| 接口 | TF 卡槽 | 无 | 本板确实没有卡座 |
| 接口 | 3.0 口切 host | 需改 DT | 固定 `peripheral`；切 host 会掐断 gadget，必须重启恢复 |
| 系统 | 日志占用 | 已限制 | `/var/log` 挂 zram，`disk-guard` 定时清理；串口刷屏已去除 |
| 启动 | 启动告警 | 良性 | `rkvdec2/rkvenc` 的 `No niu reset resource`、`clk_get` 失败等可降级，编解码实测正常 |

## 仓库结构

目录在前、文件在后；同级按名称排序。

```text
Armbian-SY910/
├── .gitignore
├── LICENSE
├── MANIFEST.md5
├── MANIFEST.sha256
├── NOTICE.md
├── README.md
├── check-image.sh
├── docs/
│   ├── RELEASE.md
│   ├── UPLOAD.md
│   ├── images/
│   │   └── serial-console.png
│   ├── 刷机指南.md
│   ├── 改造记录.md
│   └── 镜像校验.md
├── dtb/
│   ├── fix25.dts / .dtb
│   ├── fix29.dts / .dtb
│   ├── fix30.dts / .dtb
│   └── fix31.dts / .dtb
├── flash.sh
├── images/
│   ├── boot.img.gz
│   └── root.img.gz
├── patches/
│   ├── 5g-regdom/
│   │   └── cfg80211.conf
│   ├── net-led/
│   │   ├── 90-sy910-led
│   │   ├── sy910-led.service
│   │   ├── sy910-led.sh
│   │   └── sy910-led.timer
│   ├── ssh/
│   │   └── ssh-host-keys.service
│   ├── README.md
│   └── sprdwl-5g-channel-fix.patch
├── scripts/
│   ├── export-image.sh
│   └── preflight-audit.sh
└── tools/
    ├── rk3528_spl_loader_v1.07.104.bin
    └── rkdeveloptool
```

- `dtb/fix25` → `fix31` 按版本递增；`fix31` 是 v1.0.2 当前生效版本，新增 `gm8220-reset`，不再把 `net-red` 当灯。
- `images/` 里的两个 `.img.gz` 走 Release，不进 Git。
- `check-image.sh` 随仓库发布；`verify.sh` 是作者本地旧脚本，不发布。

## 许可与免责

- `rkdeveloptool`、`rk3528_spl_loader` 来自 Rockchip 官方工具链。
- 镜像内的 `wcnmodem.bin`、`bt_configure_pskey.ini` 等固件/校准文件版权归 Unisoc 及原始厂商所有，**仅作个人刷机与研究用途，请勿商用**。
- 刷机会清空原厂系统，请先自行备份各分区。变砖风险自负。
- 原厂固件属于运营商定制系统，本仓库不包含其任何内容。
