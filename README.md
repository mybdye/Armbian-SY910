# 炫影 SY910 → Armbian（RK3528）

> 当前镜像版本：`Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`

把中国移动定制的「炫影 SY910」智慧小盒（瑞芯微 RK3528）刷成 Armbian，做成一个可编程的 Linux 小主机。

本项目是一个独立项目：目标只有一个——把这块运营商定制小盒变成一台**完整可用、可远程维护**的 Linux 小主机，并把踩过的坑写成可复现的文档。

> **仓库边界**：这里只放 Armbian 底包（内核/DTB/驱动/固件/LED/HDMI/SSH 等 OS 层）。哨兵查看器、飞书推送、Tailscale、配网 AP 等应用层改动不在本仓库。

它天然具备两类能力，适合做边缘小节点：USB 3.0 口可作 **gadget**（把自己伪装成 U 盘/网卡接入主机），USB 2.0 口作 **host**（挂 U 盘、网卡等外设），两者可同时工作。

> 状态：WiFi（5G）、蓝牙（配对/连接）、USB 2.0 host（双设备并行）、USB 3.0 gadget、三颗可用状态灯（WiFi 红/白 + 电源白）、HDMI 1080p 输出、硬件解码/编码（MPP）全部实测可用。`net-red` 是 USB HUB 复位，不是灯。
> 未解决：Type-C 不走数据（详见「已知问题」）。
> 说明：本机**没有 RJ45 网口**——三面接口只有 3×USB-A、Type-C（供电）和 HDMI，联网只能靠板载 WiFi 或 USB 网卡。

![SY910 串口控制台登录后的系统状态](docs/images/serial-console.png)

*串口控制台（`ttyS0`，115200 8N1）登录后的画面，机型标识、负载、温度、存储都是实时值。图中 IP 地址已隐去。*

## 硬件

| 项目 | 规格 |
|---|---|
| SoC | Rockchip RK3528（4×Cortex-A53） |
| 内存 / 存储 | 2GB LPDDR4X / 8GB eMMC |
| 板号 | `RK3528_LPDDR4X` / `JJW7.820.10197054` / `2024-03-28-V2` |
| 无线 | Unisoc UWE5621DS（WiFi 2.4G/5G + BT，SDIO 一体） |
| USB | 蓝色 USB-A 3.0 ×1（device/gadget）<br>USB-A 2.0 ×2（挂在 GM8220S HUB 后，host） |
| 其它 | Type-C（**仅供电，不走数据**）、HDMI、**无 TF 卡槽** |
| 调试口 | 板载 4 孔 UART 排针，**G-T-R-V**（115200 8N1，详见 [docs/刷机指南.md](docs/刷机指南.md#12-串口调试口)） |

## 镜像内容

- **Armbian-unofficial 26.11.0-trunk trixie**（Debian 13），内核 `6.12.81-rk35xx-ophub`（aarch64）
- 分区布局：
  - `mmcblk0p1` boot，512MB，起始 LBA **32768**
  - `mmcblk0p2` rootfs，7GB，起始 LBA **1081344**（写入的是整分区逐字节快照，刷完即是全容量）
- 相对上游镜像已修复的问题（详见 [docs/改造记录.md](docs/改造记录.md)）：
  1. **WiFi 固件不匹配**（上游 `wcnmodem.bin` 与 UWE5621DS 不符，一连接就把芯片打挂）→ 换用原厂固件
  2. **蓝牙初始化失败**（内核下发 `Write Default Link Policy` 含 Park 位被控制器拒）→ 改 pskey 特性位
  3. **蓝牙无法配对**（无屏幕设备缺配对代理）→ 常驻 `bt-agent`
  4. **两个 USB 2.0 口零枚举**（HUB 复位脚被误当成 LED 且默认拉低）→ 开机释放复位
  5. **LED 引脚被误当成灯**（`net-red` 实际是 USB HUB 复位；WiFi 红灯是 `ir`）→ DTB 只保留 `ir`/`net-green`/`pwr-green`，HUB 复位改成 `gpio-hog`
  6. **日志把 eMMC 写爆** → `/var/log` 走 zram + 定时磁盘守卫
  7. **NetworkManager 不接管 wlan0** → 开机自愈服务
  8. **HDMI 无输出**（DT 里同一节点 `status` 重复写 `disabled`，FDT 取第一条）→ 清理重复属性，VOP/HDMI 上线
  9. **HDMI 只有 720x576**（本板 DDC 线路读不到显示器 EDID）→ 内核注入 `edid/1920x1080.bin`，固定 1080p60
  10. **串口被 `sdiohal_cp_sleep_wakeup entry` 刷屏**（驱动 `CONFIG_CPLOG_DEBUG` 打印 + cmdline `ignore_loglevel`）→ 用 RK 板级开关重编 `uwe5622_bsp_sdio` 并去掉两行打印
  11. **硬件编解码**：内核 MPP 栈（`/dev/mpp_service`）开箱可用，镜像内附带 `librockchip_mpp`
12. **5GHz 连接必崩**（驱动无信道提示时把 `channel=0` 传给固件，射频层断言自毁）→ 打补丁反查信道 + 禁止 0；`wifi_56630001_3ant.ini` 从 56630000 版换回原厂
13. **首启 SSH 起不来**（镜像刻意不带主机密钥，而系统没有开机重建机制）→ `ssh-host-keys.service` 在 sshd 之前补 `ssh-keygen -A`
14. **LED 轮询脚本常驻且抖动**→ 改成 NetworkManager dispatcher 事件 + 30s 复检定时器，闪灯交给内核 LED timer
15. **5G 高频段扫描表缺 UNII-3**（`cfg80211` 以 `ieee80211_regdom=00` 初始化，149–165 被裁掉）→ 加 `/etc/modprobe.d/cfg80211.conf` 固定 `CN`

## 快速开始

### 1. 准备

- macOS 或 Linux（Windows 请用 Rockchip 官方 `RKDevTool`，步骤等价，只是命令换成 GUI）
- 下载本仓库 Release 页面里的 `boot.img.gz`、`root.img.gz` 放进 `images/`
  （仓库公开后可直接下载；未公开时需先 `gh auth login` 或网页登录：
  `gh release download "Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203" -p "*.img.gz" -D images`）
- Apple Silicon 需要 Rosetta 2（`rkdeveloptool` 是 x86_64 二进制）：
  `softwareupdate --install-rosetta`

### 2. 进入 Maskrom

盒子的 eMMC 里有原厂系统，必须先进 **Maskrom** 才能覆盖：

1. 拔掉电源
2. 用镊子短接**主板背面两个圆形焊盘**（Maskrom 触点，位置见 [docs/刷机指南.md](docs/刷机指南.md)）
3. 保持短接的同时插上电源（USB 线接蓝色 3.0 口，另一端接电脑）
4. 短接保持 1~2 秒后松开
5. 此时盒子处于 Maskrom，屏幕无任何显示；电脑上 `rkdeveloptool ld` 能看到设备

### 3. 刷入

```bash
cd Armbian-SY910
./flash.sh          # 自动等待 Maskrom、写 boot/rootfs、复位
```

脚本会自动等待 Maskrom、下载 loader、写 boot（LBA 32768）、写 rootfs（LBA 1081344）、复位设备。

### 3.5 先核对文件

```bash
md5sum -c MANIFEST.md5                          # 压缩包 md5（macOS: md5 -r -c MANIFEST.md5）
gunzip -c images/root.img.gz | wc -c            # 必须是 7096745472
gunzip -c images/root.img.gz | sha256sum        # 与 MANIFEST.sha256 一致
```

长度和 sha256 都对再刷。更细的分层校验判据见 [docs/镜像校验.md](docs/镜像校验.md)。

### 4. 首次启动

- 首次开机**不需要 fsck，也不会扩容**：镜像本身就是 `fsfreeze` 冻结窗口里的整分区快照，开机只做正常挂载，通常 1 分钟内到登录界面
- 默认账号：`root` / `1234`
- 默认网络：USB gadget `usb0` = `10.10.10.2/24`，用一根 USB 线接蓝色 3.0 口到电脑，即可 `ssh root@10.10.10.2`
- WiFi 需要在首次开机后自行配置：

```bash
nmcli device wifi list
nmcli device wifi connect "你的SSID" password "你的密码"
```

## 已知问题

| 问题 | 状态 | 说明 |
|---|---|---|
| HDMI 分辨率 | 已用 EDID 注入解决 | 本板 DDC 线路不通（`i2c-8` 上 0x50 无响应），内核固定注入 `edid/1920x1080.bin`，实际输出 1920x1080p60；换显示器若想改分辨率，改 `armbianEnv.txt` 里 `edid_firmware=edid/1920x1080.bin` 即可（`/lib/firmware/edid/` 下有各分辨率） |
| 硬件编解码 | 可用 | 走 Rockchip MPP 厂商栈（`/dev/mpp_service`），**没有** `/dev/video*` 是正常的。实测 720p：HEVC 解码 795fps、H.264 解码 92.9fps、HEVC 编码 106.7fps、H.264 编码 98.6fps |
| 以太网 | 本机无此接口 | 整机三面只有 3×USB-A、Type-C（供电）、HDMI，没有 RJ45。SoC 侧两个控制器（`ethernet@ffbd0000` / `ethernet@ffbe0000`）在本机 DTB 中均为 `disabled`，不生成 `eth0`，`dmesg` 里也没有 gmac 记录；只有换用上游 demo 板 DTB 时才会打印 `Cannot attach to PHY (-110)`，属良性 |
| Type-C 口 | 只能供电 | D+/D- 未引出，不参与数据 |
| TF 卡槽 | 无 | 本板确实没有卡座 |
| 3.0 口切 host | 需改 DT | 固定 `dr_mode="peripheral"`；切 host 会掐断 gadget，必须重启恢复 |
| 日志占用 | 已限制 | `/var/log` 挂 zram，`disk-guard` 定时兜底；串口刷屏已去除 |
| 5GHz 连接 | 已修复 | 两个独立坑：①驱动 `sprdwl_cfg80211_connect` 把 `channel=0` 下发固件，射频层 `rf_marlin.c:1153` 断言自毁；②`cfg80211` 以 `ieee80211_regdom=00` 初始化，149–165 被裁掉。已打信道补丁、固定 `CN`、换回原厂 `wifi_56630001_3ant.ini`（详见 [docs/改造记录.md](docs/改造记录.md) §16、§21） |
| 启动告警 | 良性 | `rkvdec2/rkvenc` 的 `No niu reset resource`、`clk_get` 失败、`venc devfreq` 失败等均为可降级，编解码实测正常 |
| 路由器里的设备名 | 缓存问题 | 设备 `hostname` 已是 `sy910`，`NetworkManager` 也配了 `ipv4.dhcp-send-hostname=true`；若路由器后台仍显示 `android`，那是原厂固件时期的 DHCP 租约缓存（按 MAC 记录），在路由器侧删除该设备/清租约后重新接入即可 |

## 目录结构

```
Armbian-SY910/
├── flash.sh                 # 一键刷机脚本
├── check-image.sh           # 刷机前离线自检（结构/内容/隐私/清单）
├── MANIFEST.md5             # md5 清单（镜像/工具/DTB）
├── MANIFEST.sha256          # 解压流 sha256（分区级）
├── LICENSE                  # MIT（原创部分）
├── NOTICE.md                # 第三方固件版权与使用边界
├── README.md
├── images/                  # boot.img.gz / root.img.gz（Release 下载，git 忽略）
├── tools/
│   ├── rkdeveloptool        # Rockchip 刷机工具（x86_64）
│   └── rk3528_spl_loader_v1.07.104.bin
├── patches/                 # 底包级改动（5G 信道补丁 + regdom 配置 + LED 联动 + 首启 SSH 密钥）
├── scripts/                 # 设备侧工具：preflight-audit.sh（导出前审计）、export-image.sh（冻结窗口导出 + 自检 + 并行压缩）
├── dtb/
│   ├── fix31.dts / .dtb     # v1.0.2 当前生效：fix30 + net-red 改 gpio-hog（HUB 复位，不再当灯）
│   ├── fix30.dts / .dtb     # v1.0.1 历史：HDMI/VOP 上线，但仍把 net-red 当 LED
│   ├── fix29.dts / .dtb     # 中间版：尝试改 gpio-hog 但漏了 gpio-hog; 属性，且删掉 WiFi 红灯 ir，不完整
│   └── fix25.dts / .dtb     # 原始（HDMI 关闭，作为回滚基线）
└── docs/
    ├── images/serial-console.png  # README 里的串口控制台截图（IP 已隐去）
    ├── 刷机指南.md           # 详细步骤 + Maskrom 触点 + 串口 + 排障
    ├── 改造记录.md           # 每一项修复的技术细节（WiFi/蓝牙/USB/LED/HDMI/硬解）
    ├── 镜像校验.md           # 导出后怎么确认镜像可用（L1~L5 分层 + 隐私清零）
    ├── RELEASE.md            # Release 文案（含 SHA256）
    └── UPLOAD.md             # 发布到 GitHub 的步骤
```

## 镜像信息

**版本标识**：`Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`
（基座 Armbian 26.11 trunk 快照 + ophub 6.12.81 内核 + sy910 机型 + 项目 v1.0.2 + 构建日期）

| 文件 | 大小 | 解压后 | 写入 LBA |
|---|---|---|---|
| `boot.img.gz` | 95 MB | 535,822,336 B | 32768 |
| `root.img.gz` | 764 MB | 7,096,745,472 B | 1081344 |

压缩包 SHA256 与解压流 SHA256 分开列出，完整校验方式见 [docs/RELEASE.md](docs/RELEASE.md) 和 [docs/镜像校验.md](docs/镜像校验.md)。

## 许可与免责

- `rkdeveloptool`、`rk3528_spl_loader` 来自 Rockchip 官方工具链
- 镜像内的 `wcnmodem.bin`、`bt_configure_pskey.ini` 等固件/校准文件版权归 Unisoc 及原始厂商所有，**仅作个人刷机与研究用途，请勿商用**
- 刷机会清空原厂系统，请先自行备份（`dd` 出各分区）。变砖风险自负
- 原厂固件属于运营商定制系统，本仓库不包含其任何内容
