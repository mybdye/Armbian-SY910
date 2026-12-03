#!/bin/sh
# 在设备本地导出分区镜像。冻结窗口不依赖网络存活，也不往被冻结的文件系统写任何东西。
#
# 每条规则都对应一次真实踩坑：
#   1. fsfreeze 与解冻成对出现，用 trap 保证任何退出路径（含 ssh 断开触发 SIGHUP）都解冻。
#      —— 之前客户端一断，设备就永远冻结，只能断电。
#   2. 冻结期间输出**只能写 tmpfs**：往被冻结的 / 写文件会直接卡死。
#      脚本会检查输出路径所在文件系统，在同一条 fs 上就拒绝执行。
#   3. 除镜像数据外所有输出走 stderr，码流里只有 gzip 字节（echo 混进码流的坑踩过两次）。
#   4. 导出后立刻 gzip -t + 解压流 sha 与冻结窗口 sha 比对，不一致就删文件。
#   5. 根分区导出前抹 ext4 journal 数据区（跳过首块保住 journal 超级块）。
#
# 用法（设备上执行）：
#   ./export-image.sh root [/dev/shm/root.img.gz]
#   ./export-image.sh boot [/dev/shm/boot.img.gz]

set -u

PART="$1"
OUT="${2:-/dev/shm/$PART.img.gz}"

die() { echo "ERROR: $*" 1>&2; exit 1; }
say() { echo "$*" 1>&2; }

case "$PART" in
    root) DEV=/dev/mmcblk0p2; SRC=/
    ;;
    boot) DEV=/dev/mmcblk0p1; SRC=/boot
    ;;
    *) die "用法: $0 root|boot [输出文件]" ;;
esac
[ -b "$DEV" ] || die "$DEV 不存在"
mountpoint -q "$SRC" || die "$SRC 未挂载"

# 输出必须落在 tempfs 等非冻结文件系统上
OUTFS=$(df -P "$(dirname "$OUT")" 2>/dev/null | awk 'NR==2{print $6}')
[ -n "$OUTFS" ] || die "无法确定输出路径所在文件系统: $OUT"
[ "$OUTFS" != "$SRC" ] || die "输出不能写进被冻结的 $SRC（会卡死），请用 /dev/shm"

# 隐私闸门：持久化日志必须已清空。
# /var/log 是 zram（内存），真正落盘的是 /var/log.hdd —— 只清 /var/log 等于没清。
# /root 下的 kern_*.log / uptick_*.log 由 kernlog、uptick 两个服务持续写入，也必须在导出前停服务并删除。
if [ "$PART" = root ]; then
    if [ -n "$(find /var/log.hdd -maxdepth 1 -type f -size +0 2>/dev/null | head -1)" ]; then
        die "/var/log.hdd 仍有非空日志（落盘的 /var/log），先清空再导出"
    fi
    if [ -n "$(find /root -maxdepth 1 -name '*.log' -size +0 2>/dev/null | head -1)" ]; then
        die "/root 仍有 .log（kernlog/uptick 在写），先 stop 这两个服务再删"
    fi
fi

FROZEN=""
unfreeze() {
    [ -n "$FROZEN" ] || return 0
    fsfreeze -u "$FROZEN" 1>&2
    say "已解冻 $FROZEN"
    FROZEN=""
}
trap 'unfreeze' EXIT INT TERM HUP

say "冻结 $SRC ……"
fsfreeze -f "$SRC" || die "fsfreeze -f $SRC 失败"
FROZEN="$SRC"

if [ "$PART" = root ]; then
    say "抹 journal 数据区（blk 327681..344063）……"
    dd if=/dev/zero of="$DEV" bs=4096 seek=327681 count=16383 conv=notrunc 2>/dev/null \
        || die "journal 抹除失败"
fi

say "计算 $DEV 的 sha256 ……"
FROZEN_SHA=$(sha256sum "$DEV" | cut -d' ' -f1)
[ -n "$FROZEN_SHA" ] || die "sha256sum 失败"
say "冻结窗口 sha=$FROZEN_SHA"

say "压缩中 → $OUT"
# 并行 gzip：有 pigz 就用（4 核约 2.4 倍速），产物仍是标准 .gz，flash.sh 那套不用改
if [ -x /dev/shm/pigz ]; then
    COMP="/dev/shm/pigz -1 -p$(nproc)"
elif command -v pigz >/dev/null 2>&1; then
    COMP="pigz -1 -p$(nproc)"
else
    COMP="gzip -1"
fi
say "压缩器: $COMP"
if ! $COMP -c "$DEV" > "$OUT"; then
    rm -f "$OUT"; die "压缩失败，已删除半成品"
fi

unfreeze

# ---------- 自检（解冻后执行）----------
say "自检：gzip 完整性 ……"
gzip -t "$OUT" || { rm -f "$OUT"; die "gzip 校验失败，已删除"; }

say "自检：解压流大小 / sha ……"
BYTES=$(gunzip -c "$OUT" | wc -c)
STREAM_SHA=$(gunzip -c "$OUT" | sha256sum | cut -d' ' -f1)
[ "$BYTES" -gt 0 ] || { rm -f "$OUT"; die "解压流为空"; }
[ "$STREAM_SHA" = "$FROZEN_SHA" ] || {
    rm -f "$OUT"
    die "sha 不一致（流=$STREAM_SHA 冻结窗口=$FROZEN_SHA），已删除"
}

printf '%s  %s\n' "$FROZEN_SHA" "$OUT" > "$OUT.sha256" 2>/dev/null || true
say "OK bytes=$BYTES sha256=$FROZEN_SHA"
say "输出: $OUT"
