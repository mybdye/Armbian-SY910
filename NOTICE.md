# 第三方组件与版权声明（NOTICE）

本仓库分为两类内容，版权归属不同，请分别对待。

## 1. 本仓库原创部分（MIT）

- `flash.sh`、`MANIFEST.md5`、`MANIFEST.sha256`
- `README.md`、`docs/**`（刷机指南、改造记录、本文件、Release 文案）
- `dtb/fix29.dts`、`dtb/fix30.dts`、`dtb/fix31.dts` 中新增/修改的部分（基于厂商原始 DTS 修改）
- `patches/5g-regdom/cfg80211.conf`（仅一行内核模块参数）

许可见 [LICENSE](LICENSE)。

## 2. 第三方内容（版权归原权利人，不适用 MIT）

| 内容 | 位置 | 权利归属 | 说明 |
|---|---|---|---|
| `rkdeveloptool` | `tools/rkdeveloptool` | Rockchip 官方工具链 | 刷机工具，x86_64 二进制 |
| `rk3528_spl_loader_v1.07.104.bin` | `tools/` | Rockchip | SPL 引导加载器 |
| 原厂 DTB/DTS | `dtb/fix25.*`（基线部分） | 原设备厂商 | 仅作回滚基线与研究；fix29/30/31 是在其上的修改版 |
| `wcnmodem.bin` | **仅存在于镜像内**（Release 的 `root.img.gz`） | Unisoc / 原厂 | WiFi/BT 射频固件 |
| `bt_configure_pskey.ini` | **仅存在于镜像内** | 原厂 | 蓝牙 pskey 配置 |
| `wifi_56630001_3ant.ini` | **仅存在于镜像内** | 原厂 | WiFi 天线校准 |
| Armbian 基础系统 | 镜像内 | Armbian 项目（GPL/各组件原许可） | 上游发行版 |

## 3. 使用边界

- 以上第三方内容**仅随镜像分发给持有同型号设备的个人，用于刷机修复与研究**
- **不得商用**，不得单独提取后二次分发、售卖
- 镜像不含原厂 Android 系统的任何应用、UI、运营商定制内容；分区已被 Armbian 完全覆盖
- 镜像不含任何使用者的 WiFi 配置、SSH 密钥、命令行历史；`images/` 不进仓库，只作为 Release 附件
- 若权利人认为本仓库的某份文件不宜公开，请提 Issue，会在确认后立即移除

## 4. 免责

刷机会**清空**设备原厂系统，且存在变砖风险。作者不对任何数据丢失、硬件损坏、保修失效负责。
