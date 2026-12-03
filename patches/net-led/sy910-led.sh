#!/bin/sh
# SY910 网络状态灯（事件驱动版）
#   白灯(net-green) 常亮 = WiFi 已连接 且 外网可达
#   红灯(ir) 0.4s 闪烁    = WiFi 已连接 但 外网不可达
#   红灯(ir) 常亮         = WiFi 未连接
# 警告：net-red(gpio4_13) 在本 DT 里是 USB HUB 复位脚，绝不能当作灯用
#
# 触发方式（不再常驻轮询）：
#   - NetworkManager dispatcher: interface-up / interface-down / connectivity-change
#   - systemd timer: 每 30s 复检一次外网可达性

pick() { for c in "$@"; do [ -e "/sys/class/leds/$c/brightness" ] && { echo "/sys/class/leds/$c"; return; }; done; }
WHITE=$(pick net-green wifi-green)
RED=$(pick ir wifi-red)
[ -n "$WHITE" ] && [ -n "$RED" ] || exit 0

white_on()  { [ "$(cat "$WHITE/brightness")" = 1 ] || echo 1 > "$WHITE/brightness"; }
white_off() { [ "$(cat "$WHITE/brightness")" = 0 ] || echo 0 > "$WHITE/brightness"; }
red_off()   { echo none > "$RED/trigger" 2>/dev/null; echo 0 > "$RED/brightness"; }
red_steady(){ echo none > "$RED/trigger" 2>/dev/null; echo 1 > "$RED/brightness"; }
red_blink() {
    # delay_on/delay_off 只在 trigger=timer 生效后才出现并可写，必须先切 trigger
    echo timer > "$RED/trigger" 2>/dev/null
    echo 400 > "$RED/delay_on" 2>/dev/null
    echo 600 > "$RED/delay_off" 2>/dev/null
    echo 1 > "$RED/brightness"      # 闪烁由内核 LED timer 驱动，脚本里没有 sleep
}

wdev=$(nmcli -t -f DEVICE,TYPE device status 2>/dev/null | awk -F: '$2=="wifi"{print $1; exit}')
[ -n "$wdev" ] || wdev=wlan0

if ! iw dev "$wdev" link 2>/dev/null | grep -q '^Connected'; then
    white_off; red_steady
    exit 0
fi

# 已连链路：外网可达必须由真实探测确认（不用 getent——它会命中 DNS 缓存，
# 断网也可能返回上次的结果；也不采信 nmcli connectivity，那是缓存状态）
net_ok=0
ping -c 1 -W 2 -I "$wdev" 223.5.5.5 >/dev/null 2>&1 && net_ok=1
if [ "$net_ok" = 0 ]; then
    ping -c 1 -W 2 -I "$wdev" 114.114.114.114 >/dev/null 2>&1 && net_ok=1
fi
# ICMP 被策略拦截的网络，用一次固定 IP 的 TCP 建连兜底（不经 DNS，绕开解析缓存）
if [ "$net_ok" = 0 ] && command -v curl >/dev/null 2>&1; then
    curl -sS -m 4 -k --interface "$wdev" -o /dev/null "https://180.101.50.242/" 2>/dev/null && net_ok=1
fi

if [ "$net_ok" = 1 ]; then
    red_off; white_on
else
    white_off; red_blink
fi
