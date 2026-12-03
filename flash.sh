#!/bin/bash
# SY910 (RK3528) Armbian 一键刷机脚本 —— macOS / Linux
# 用法: ./flash.sh
set -uo pipefail

cd "$(dirname "$0")"

RK="./tools/rkdeveloptool"
LOADER="./tools/rk3528_spl_loader_v1.07.104.bin"
P1_LBA=32768          # boot 分区起始 LBA（512B 扇区）
P2_LBA=1081344        # rootfs 分区起始 LBA
EXPECT_BOOT=535822336     # boot 分区字节数（1,046,528 扇区 × 512）
EXPECT_ROOT=7096745472    # rootfs 分区字节数（13,860,831 扇区 × 512）
TMPDIR_FLASH="${TMPDIR:-/tmp}/sy910-flash"

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; NC=$'\033[0m'
info() { echo "${GRN}[*]${NC} $*"; }
warn() { echo "${YEL}[!]${NC} $*"; }
die()  { echo "${RED}[x]${NC} $*" >&2; exit 1; }

# ---------- 前置检查 ----------
[ -x "$RK" ] || die "找不到可执行的 $RK（Windows 请改用 tools/rkdeveloptool.exe，并手动执行脚本里的命令）"
[ -f "$LOADER" ] || die "缺少 loader: $LOADER"
for f in images/boot.img.gz images/root.img.gz; do
    [ -f "$f" ] || die "缺少镜像: $f（请从 Release 页面下载后放进 images/）"
done

# 镜像完整性：有清单就先验 md5，避免拿半截文件去刷
if [ -f MANIFEST.md5 ]; then
    info "校验镜像 md5（MANIFEST.md5）…"
    if command -v md5sum >/dev/null 2>&1; then
        md5sum -c MANIFEST.md5 || die "镜像 md5 与清单不符：文件可能下载损坏，请重新下载 Release 附件"
    else
        while read -r sum f; do
            [ -f "$f" ] || continue
            got=$(md5 -q "$f")
            [ "$got" = "$sum" ] || die "$f md5 不符（期望 $sum，实际 $got），请重新下载 Release 附件"
        done < MANIFEST.md5
    fi
    info "md5 校验通过"
fi

FREE_MB=$(df -m . | awk 'NR==2{print $4}')
NEED_MB=$(( 7000 ))
[ "$FREE_MB" -lt "$NEED_MB" ] && die "磁盘剩余 ${FREE_MB}MB，解压 rootfs 需要约 ${NEED_MB}MB，请先清理空间"

if [ "$(uname)" = "Darwin" ] && [ "$(uname -m)" = "arm64" ] && ! arch -x86_64 /usr/bin/true 2>/dev/null; then
    warn "当前是 Apple Silicon，rkdeveloptool 是 x86_64 二进制，需要已安装 Rosetta 2（softwareupdate --install-rosetta）"
fi

mkdir -p "$TMPDIR_FLASH"

# ---------- 等待 Maskrom ----------
cat <<'EOF'

================ SY910 刷机 ================
请按以下顺序操作硬件（顺序必须严格）：

  1. 拔掉盒子的电源
  2. 用镊子 / 回形针 短接主板背面的两个圆形焊盘（Maskrom 触点）
  3. 保持短接的同时插上电源
  4. 短接保持 1~2 秒后松开
  5. 盒子此时处于 Maskrom 模式，屏幕不会有任何显示

短接触点位置见 docs/刷机指南.md 的图片说明（背面两个圆形焊盘）。
EOF

info "等待设备进入 Maskrom（最多等 120 秒）…"
DEV_OK=0
for i in $(seq 1 60); do
    if "$RK" ld 2>/dev/null | grep -qiE "Maskrom|Loader"; then DEV_OK=1; break; fi
    printf '.'
    sleep 2
done
echo
[ "$DEV_OK" = 1 ] || die "未检测到 Maskrom 设备。请确认：USB 线接的是蓝色 3.0 口、短接是否确实保持、换一根数据线再试"

"$RK" ld

# ---------- 下载 loader ----------
info "下载 SPL loader…"
"$RK" db "$LOADER" || die "loader 下载失败，请重新进入 Maskrom 再试"

# ---------- 写 boot ----------
info "解压 boot 镜像…"
gunzip -c images/boot.img.gz > "$TMPDIR_FLASH/boot.img" || die "boot.img.gz 解压失败（文件可能损坏，请核对 md5）"
SIZE=$(stat -f%z "$TMPDIR_FLASH/boot.img" 2>/dev/null || stat -c%s "$TMPDIR_FLASH/boot.img")
[ "$SIZE" = "$EXPECT_BOOT" ] || die "boot.img 解压后 ${SIZE} 字节，应为 ${EXPECT_BOOT}（镜像不完整）"
info "写入 boot 分区（LBA ${P1_LBA}，$((SIZE/1024/1024))MB）…"
"$RK" wl "$P1_LBA" "$TMPDIR_FLASH/boot.img" || die "boot 写入失败"
rm -f "$TMPDIR_FLASH/boot.img"

# ---------- 写 rootfs ----------
info "解压 rootfs 镜像（约 7GB，需要几分钟）…"
gunzip -c images/root.img.gz > "$TMPDIR_FLASH/root.img" || die "root.img.gz 解压失败（请核对 md5）"
SIZE=$(stat -f%z "$TMPDIR_FLASH/root.img" 2>/dev/null || stat -c%s "$TMPDIR_FLASH/root.img")
[ "$SIZE" = "$EXPECT_ROOT" ] || die "root.img 解压后 ${SIZE} 字节，应为 ${EXPECT_ROOT}（镜像不完整）"
info "写入 rootfs 分区（LBA ${P2_LBA}，$((SIZE/1024/1024/1024))GB）…"
"$RK" wl "$P2_LBA" "$TMPDIR_FLASH/root.img" || die "rootfs 写入失败"
rm -f "$TMPDIR_FLASH/root.img"

# ---------- 收尾 ----------
info "写入完成，复位设备…"
"$RK" rd >/dev/null 2>&1 || warn "复位命令返回异常，直接断电重启即可"

rmdir "$TMPDIR_FLASH" 2>/dev/null

cat <<EOF

================ 完成 ================
盒子会自动重启（镜像为整分区快照，首次开机不需要 fsck、也不扩容，约 1 分钟到登录界面）。

默认网络：
  USB gadget  usb0  10.10.10.2/24     （蓝色 3.0 口接电脑即可）
  SSH         root@10.10.10.2

首次开机需要自己配置 WiFi：
  nmcli device wifi list
  nmcli device wifi connect "你的SSID" password "你的密码"

详细说明见 README.md 和 docs/刷机指南.md
EOF
