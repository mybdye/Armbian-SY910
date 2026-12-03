# patches — SY910 的底包级改动

这里的文件不进 `images/` 镜像；它们是**源码/配置/服务级补丁**，配合 ophub 的 Armbian 构建源码（`uwe5622` 无线驱动）或已刷好的底包使用。
镜像本体里已经包含这些改动，这里给出源码与配置是为了可复现与可审查。

## 1. `sprdwl-5g-channel-fix.patch`

**问题**：5GHz 连接时驱动把 `channel=0` 下发固件。

`cfg80211_connect` 在 `sme->channel` 与 `sme->channel_hint` 都为空时不填 `con.channel`，结构体里保持 0；固件侧 `rf_marlin.c:1153` 的
`IS_2G_CHANNEL(ch) || IS_5G_CHANNEL(ch)` 断言失败，直接自毁——表现为连 5G 时 WiFi 整块消失、`sdiohal` 刷屏、需要重启。

**改法**（两处，均在 `unisocwifi/cfg80211.c`）：

1. 没有信道提示时，用 `sme->bssid` / `sme->bssid_hint` 调 `cfg80211_get_bss()` 从扫描缓存反查 BSS，取
   `bss->channel->center_freq` 换算成信道号回填 `con.channel`；查不到才打日志。
2. `sprdwl_connect()` 调用前兜底：`if (!con.channel) return -EINVAL`，宁可连接失败也绝不把 0 交给固件。

**应用**（在 uwe5622 驱动源码根目录，`unisocwifi/` 的上一级）：

```bash
patch -p1 --dry-run < sprdwl-5g-channel-fix.patch   # 先干跑
patch -p1            < sprdwl-5g-channel-fix.patch
```

补丁已用 `patch -p1` 对原始源码验证过：干跑通过，应用后与实测编译的源码逐字节一致。

**编译**（在设备上原生编译，需要匹配的内核头文件）：

```bash
KD=/lib/modules/$(uname -r)/build
SRC=/root/uwe5622-rk          # 驱动源码

# ① BSP 模块（提供 sprdwl_ng 依赖的符号）
cd $SRC/unisocwcn
make -C $KD M=$PWD CONFIG_RK_WIFI_DEVICE_UWE5622=m modules

# ② WiFi 模块：必须带上 BSP 的符号表，否则 modpost 报一堆 undefined!
cd $SRC/unisocwifi
make -C $KD M=$PWD CONFIG_WLAN_UWE5622=m \
     UNISOC_BSP_INCLUDE=$SRC/unisocwcn/include \
     KBUILD_EXTRA_SYMBOLS=$SRC/unisocwcn/Module.symvers \
     modules
```

产物 `unisocwifi/sprdwl_ng.ko` 安装到 `/lib/modules/$(uname -r)/updates/uwe5622/`，`depmod -a` 后重载模块生效。
只编 WiFi 模块时，若 BSP 那次编译因缺配置宏失败（`POWERUP_WAIT_MS` 等未定义），可直接复用上一次完整构建留下的
`Module.symvers`，不必强求 BSP 重编。

实测：重载后连 5GHz（ch149 / 5745）握手成功、DHCP 拿到地址、ICMP 通、dmesg 无断言。

## 2. `5g-regdom/cfg80211.conf` —— 固定 5G 频段表为 CN

**问题**：`cfg80211` 以 `ieee80211_regdom=00`（世界域）初始化，`sprdwl_ng` 加载时按这个域建内部扫描表，UNII-3（149–165）被裁掉；之后再 `iw reg set CN` 只改 cfg80211 当前域，驱动内部表不会重建。

**修法**：

```bash
install -m 644 5g-regdom/cfg80211.conf /etc/modprobe.d/cfg80211.conf
# 文件内容：options cfg80211 ieee80211_regdom=CN
```

`cfg80211` 是模块，`modprobe` 会读这个参数；它先于 `sprdwl_ng` 加载，驱动从一开始就按 CN 建表。

## 3. `net-led/` —— 板载 LED 三态联动（事件驱动版）

灯的定义（**必须按这个来，不是随便挑一颗灯**）：

| 灯 | sysfs | 含义 |
|---|---|---|
| 电源白灯 | `pwr-green` | 上电即亮，与网络无关 |
| WiFi 白灯 | `net-green`（DT 里也叫 `wifi-green`） | 常亮 = WiFi 已连且外网可达 |
| WiFi 红灯 | `ir`（DT 里也叫 `wifi-red`） | 0.4s 闪 = 已连但外网不可达；常亮 = WiFi 未连 |

> **`net-red`（gpio4_13）是 USB HUB 的复位脚，绝对不能当灯用。** 写它会复位 HUB，USB 口整个掉。

文件：

- `sy910-led.sh` → `/usr/local/bin/sy910-led.sh`：算一次状态就退出，不常驻
- `90-sy910-led` → `/etc/NetworkManager/dispatcher.d/90-sy910-led`：链路/连通性变化时立即刷灯
- `sy910-led.service` + `sy910-led.timer` → `/etc/systemd/system/`：每 30s 复检一次外网可达性

安装：

```bash
install -m 755 sy910-led.sh /usr/local/bin/sy910-led.sh
install -m 755 -o root -g root 90-sy910-led /etc/NetworkManager/dispatcher.d/90-sy910-led
install -m 644 sy910-led.service /etc/systemd/system/sy910-led.service
install -m 644 sy910-led.timer   /etc/systemd/system/sy910-led.timer
systemctl daemon-reload
systemctl enable --now sy910-led.timer
```

三个坑（都踩过）：

1. **闪烁别用 `sleep 0.4` 忙等**：`ir` 支持 `timer` trigger，写完 `delay_on/delay_off` 交给内核驱动闪。
   但顺序不能反——`delay_on`、`delay_off` 只在 `trigger=timer` 生效之后才出现并可写，先写它们会 `Permission denied`。
2. **别把 `nmcli networking connectivity` 当真**：它是缓存值，链路在、外网断了照样可能报 `full`。判定必须用真实探测。
3. **别用 `getent hosts` 兜底**：它会命中 DNS 缓存，断网也能返回上一次的结果，导致该红闪时显示白灯。
   现用「两次 ICMP + 一次固定 IP 的 TCP 建连」三段式，最后一段绕开 DNS 解析。

验证方法（不用真断网也能测）：

```bash
iptables -I OUTPUT 1 -o wlan0 -j DROP && /usr/local/bin/sy910-led.sh    # 期望：白灭、红 400/600ms 闪
iptables -D OUTPUT 1 && /usr/local/bin/sy910-led.sh                     # 期望：白常亮、红灭
nmcli radio wifi off && /usr/local/bin/sy910-led.sh                     # 期望：白灭、红常亮
```

## 4. `ssh/ssh-host-keys.service` —— 首启自动生成 SSH 主机密钥

**问题**：镜像刻意不含 `/etc/ssh/ssh_host_*`（避免所有刷机用户共用同一份私钥），但 Armbian 没有任何开机重启生成机制。
删掉密钥后一重启，`ssh.service` 的 `ExecStartPre=/usr/sbin/sshd -t` 直接失败（主机密钥缺失），SSH 起不来，只能串口救。

**改法**：一个 `Before=ssh.service` 的一次性单元，密钥缺失时才跑 `ssh-keygen -A`：

```bash
install -m 644 ssh-host-keys.service /etc/systemd/system/ssh-host-keys.service
systemctl daemon-reload && systemctl enable ssh-host-keys.service
```

实测：停 ssh → 删密钥 → 起该服务 → 6 个密钥文件生成、`ssh` 恢复 `active`。
