#!/bin/sh
# 导出前审计：只读，不冻结、不导出。设备文件系统就是镜像内容，所以这里查出来的问题
# 全部会原样进镜像。目的是把"导出 10 分钟之后才发现脏东西"变成"导出前 5 秒发现"。
# 用法：sh preflight-audit.sh        退出码 0 = 全部通过

FAIL=0
say()  { printf '%s\n' "$*"; }
ok()   { printf '  [ OK ] %s\n' "$*"; }
bad()  { printf '  [FAIL] %s\n' "$*"; FAIL=1; }
head_(){ printf '\n== %s ==\n' "$*"; }

head_ "1. /root 白名单"
# 允许留存的只有系统自带的 shell 配置与既有工具；出现日志/备份/临时/空文件一律算脏
ALLOW='.bash_aliases .bashrc .oh-my-zsh .profile .zshrc bt-check.sh sy910diag.bak .no_rootfs_resize'
EXTRA=$(for x in /root/.* /root/*; do
    b=$(basename "$x")
    [ "$b" = "." ] || [ "$b" = ".." ] || [ "$b" = "*" ] || [ "$b" = ".*" ] && continue
    allowed=0
    for a in $ALLOW; do [ "$a" = "$b" ] && allowed=1; done
    [ "$allowed" = 1 ] || echo "$b"
done)
if [ -n "$EXTRA" ]; then bad "白名单外文件: $(echo $EXTRA)"; else ok "/root 干净"; fi
# 白名单里的文件不算脏（例如 sy910diag.bak 是老工具）、但除它以外任何 *.bak/*.log 都不允许
DIRTY=$(for x in /root/*.log /root/*.tmp /root/*.bak /root/*.bak2 /root/.ssh /root/.bash_history /root/.zsh_history; do
    [ -e "$x" ] || continue
    b=$(basename "$x")
    allowed=0
    for a in $ALLOW; do [ "$a" = "$b" ] && allowed=1; done
    [ "$allowed" = 1 ] || echo "$x"
done)
[ -n "$DIRTY" ] && bad "脏文件: $(echo $DIRTY)"
Z=$(find /root -maxdepth 1 -type f -size 0 2>/dev/null)
[ -n "$Z" ] && bad "0 字节空文件: $Z"

head_ "2. 落盘日志"
NONEMPTY=$(find /var/log.hdd -maxdepth 1 -type f -size +0 2>/dev/null)
if [ -n "$NONEMPTY" ]; then bad "非空持久日志: $(echo $NONEMPTY)"; else ok "/var/log.hdd 全空"; fi
if mountpoint -q /var/log/journal 2>/dev/null || [ -d /var/log/journal ] && [ -n "$(find /var/log/journal -type f 2>/dev/null | head -1)" ]; then
    bad "持久 journal 目录里有文件（应在 tmpfs 或已 vacuum）"
else ok "无持久 journal 落盘"; fi

head_ "3. 凭据与身份"
[ -n "$(ls /etc/ssh/ssh_host_* 2>/dev/null)" ] && bad "镜像不该带 SSH 主机密钥" || ok "无主机密钥（首启自动生成）"
[ -d /root/.ssh ] && bad "/root/.ssh 仍存在" || ok "无 /root/.ssh"

head_ "4. 网络配置"
CONF=$(ls /etc/NetworkManager/system-connections/ 2>/dev/null | tr '\n' ' ')
case "$CONF" in
    "usb0.nmconnection ") ok "仅保留 usb0 静态配置" ;;
    *) bad "system-connections 异常: [$CONF]" ;;
esac
[ -n "$(ls -A /etc/wpa_supplicant 2>/dev/null)" ] && bad "/etc/wpa_supplicant 非空" || ok "wpa_supplicant 为空"
[ -n "$(ls /var/lib/NetworkManager/timestamps /var/lib/NetworkManager/*.lease 2>/dev/null)" ] && bad "NM 时间戳/lease 残留" || ok "无 NM 残留"

head_ "5. 死单元与残留引用"
W=$(systemctl list-unit-files 2>/dev/null | grep -i 'wifi-led' | tr -s ' ' | cut -d' ' -f2 | tr '\n' ' ')
[ -n "$W" ] && bad "仍存在旧轮询单元: $W" || ok "无 wifi-led 单元"
R=$(grep -rIl 'wifi-led' /etc/systemd /usr/local/bin 2>/dev/null | head -3)
[ -n "$R" ] && bad "仍有对 wifi-led 的引用: $(echo $R)" || ok "无 wifi-led 引用"

head_ "6. 敏感串扫描（口令/SSID）"
HITS=$(grep -rIl -E 'ssid=|psk=' /etc /root /usr/local /var/lib 2>/dev/null | head -5)
[ -n "$HITS" ] && bad "敏感串命中: $(echo $HITS)" || ok "无 WiFi 口令/SSID 残留"

head_ "7. 必备件在位"
for f in /usr/local/bin/sy910-led.sh /etc/NetworkManager/dispatcher.d/90-sy910-led \
         /etc/systemd/system/sy910-led.service /etc/systemd/system/sy910-led.timer \
         /etc/systemd/system/ssh-host-keys.service /etc/modprobe.d/cfg80211.conf \
         /lib/firmware/uwe5622/wifi_56630001_3ant.ini; do
    [ -e "$f" ] || bad "缺失: $f"
done
[ -f /lib/modules/$(uname -r)/updates/uwe5622/sprdwl_ng.ko ] || bad "5G 补丁模块未安装"
for u in sy910-led.timer ssh-host-keys.service; do
    systemctl is-enabled "$u" >/dev/null 2>&1 || bad "$u 未 enable"
done
grep -qx 'options cfg80211 ieee80211_regdom=CN' /etc/modprobe.d/cfg80211.conf 2>/dev/null || bad "cfg80211.conf 不是 CN"
[ "$(wc -c < /lib/firmware/uwe5622/wifi_56630001_3ant.ini 2>/dev/null)" = "6914" ] || bad "WiFi ini 不是 6914 B 原厂版"
DTB=/boot/dtb/rockchip/rk3528-demo4-ddr4-v10-linux.dtb
if [ -f "$DTB" ]; then
    strings "$DTB" | grep -q 'gm8220-reset' || bad "DTB 缺 gm8220-reset（不是 fix31）"
    strings "$DTB" | grep -q 'net-red' && bad "DTB 仍把 net-red 暴露成 LED"
else bad "缺失: $DTB"; fi
ok "必备件检查完成"

head_ "8. 写盘干扰服务"
for u in kernlog.service uptick.service; do
    if systemctl is-active "$u" >/dev/null 2>&1; then bad "$u 仍在运行（会写 /root/*.log）"; fi
done
ok "写盘服务已停"

head_ "9. 导出目标空间"
AVAIL=$(df -k /dev/shm | awk 'NR==2{print $4}')
if [ "$AVAIL" -lt 880000 ]; then bad "/dev/shm 空间不足: ${AVAIL}KB < 880000KB"; else ok "/dev/shm 可用 ${AVAIL}KB"; fi

head_ "10. 关键组件指纹"
say "  sy910-led.sh md5: $(md5sum /usr/local/bin/sy910-led.sh 2>/dev/null | cut -d' ' -f1)"
say "  sprdwl_ng.ko    : $(md5sum /lib/modules/$(uname -r)/updates/uwe5622/sprdwl_ng.ko 2>/dev/null | cut -d' ' -f1)"
say "  WiFi ini md5   : $(md5sum /lib/firmware/uwe5622/wifi_56630001_3ant.ini 2>/dev/null | cut -d' ' -f1)"
say "  DTB md5        : $(md5sum /boot/dtb/rockchip/rk3528-demo4-ddr4-v10-linux.dtb 2>/dev/null | cut -d' ' -f1)"
say "  LED 现态       : 白=$(cat /sys/class/leds/net-green/brightness 2>/dev/null) 红=$(cat /sys/class/leds/ir/brightness 2>/dev/null)"

printf '\n'
if [ "$FAIL" -eq 0 ]; then
    say "审计通过：可以导出"
else
    say "审计未通过：先修上表 FAIL 项，别再直接导出"
fi
exit "$FAIL"
