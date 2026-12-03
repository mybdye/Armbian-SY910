#!/bin/bash
# SY910 镜像离线自检 —— 不依赖设备，刷机前在电脑上就能跑
# 用法: ./check-image.sh            （在仓库根目录执行）
# 返回码: 0 全部通过 / 1 有失败项
set -uo pipefail
cd "$(dirname "$0")"

BOOT_SIZE=535822336        # p1 字节数（1,046,528 扇区 × 512）
ROOT_SIZE=7096745472       # p2 字节数（13,860,831 扇区 × 512）

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; NC=$'\033[0m'
pass() { echo "${GRN}[PASS]${NC} $*"; }
fail() { echo "${RED}[FAIL]${NC} $*"; RC=1; }
info() { echo "${YEL}[INFO]${NC} $*"; }
RC=0

command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }
[ -f images/boot.img.gz ] || { echo "缺少 images/boot.img.gz"; exit 1; }
[ -f images/root.img.gz ] || { echo "缺少 images/root.img.gz"; exit 1; }

echo "================ 1. 压缩流完整性 ================"
for f in images/boot.img.gz images/root.img.gz; do
    if gzip -t "$f" 2>/dev/null; then pass "$f gzip 流完整（CRC 正确）"; else fail "$f gzip 流损坏"; fi
done

echo "================ 2. 长度与分区容量一致 ================"
python3 - "$BOOT_SIZE" "$ROOT_SIZE" <<'PY'
import gzip, sys
exp = {"images/boot.img.gz": int(sys.argv[1]), "images/root.img.gz": int(sys.argv[2])}
rc = 0
for path, want in exp.items():
    n = 0
    try:
        with gzip.open(path, "rb") as f:
            while True:
                b = f.read(1 << 22)
                if not b:
                    break
                n += len(b)
    except Exception as e:
        print(f"  [FAIL] {path} 解压中断: {e}"); rc = 1; continue
    if n == want:
        print(f"  [PASS] {path} 解压 {n} 字节 = 分区大小")
    else:
        print(f"  [FAIL] {path} 解压 {n} 字节，应为 {want}"); rc = 1
sys.exit(rc)
PY
[ $? -eq 0 ] || RC=1

echo "================ 3. ext4 超级块结构 ================"
python3 - "$BOOT_SIZE" "$ROOT_SIZE" <<'PY'
import gzip, struct, sys
exp = {"images/boot.img.gz": int(sys.argv[1]), "images/root.img.gz": int(sys.argv[2])}
rc = 0
for path, part in exp.items():
    with gzip.open(path, "rb") as f:       # 超级块在分区内偏移 1024
        f.seek(1024)
        sb = f.read(1024)
    magic = struct.unpack("<H", sb[56:58])[0]
    if magic != 0xEF53:
        print(f"  [FAIL] {path} 超级块 magic 不是 ext4"); rc = 1; continue
    log_bs = struct.unpack("<I", sb[24:28])[0]      # s_log_block_size
    block = 1024 << log_bs                          # 块大小（字节）
    blocks = struct.unpack("<I", sb[4:8])[0]        # s_blocks_count_lo
    blocks += struct.unpack("<I", sb[0x150:0x154])[0] << 32   # s_blocks_count_hi
    inodes = struct.unpack("<I", sb[0:4])[0]
    state = struct.unpack("<H", sb[58:60])[0]
    cap = block * blocks
    ok_size = cap <= part and (part - cap) < block
    clean = state == 0x0001
    print(f"  [{'PASS' if ok_size else 'FAIL'}] {path}: block={block} blocks={blocks} "
          f"inodes={inodes} 容量={cap} (分区 {part}，余 {part - cap} 字节)")
    print(f"         state={state:#06x} ({'clean' if clean else 'needs recovery/fsck'})")
    if not ok_size or not clean:
        rc = 1
sys.exit(rc)
PY
[ $? -eq 0 ] || RC=1

echo "================ 4. 关键内容存在性 ================"
python3 - <<'PY'
import gzip, sys
need = {
    "images/boot.img.gz": [b"edid/1920x1080.bin",
                           b"rk3528-demo4-ddr4-v10-linux.dtb",
                           b"rootdev=UUID=", b"gm8220-reset"],
    "images/root.img.gz": [b'BOARD="sy910"', b"BOARD='sy910'", b"uwe5622_bsp_sdio",
                           b"rockchip_mpp", b"usb-hub-reset",
                           b"options cfg80211 ieee80211_regdom=CN",
                           b"TPC_mode = 1"],
}
def scan(path, needles):
    hit = {n: False for n in needles}
    with gzip.open(path, "rb") as f:
        while True:
            b = f.read(1 << 22)
            if not b:
                break
            for n in needles:
                if not hit[n] and n in b:
                    hit[n] = True
    return hit
rc = 0
for path, needles in need.items():
    h = scan(path, needles)
    for n, v in h.items():
        print(f"  [{'PASS' if v else 'FAIL'}] {path} 含 {n.decode()}")
        if not v:
            rc = 1
sys.exit(rc)
PY
[ $? -eq 0 ] || RC=1

echo "================ 5. 隐私与密钥泄漏 ================"
python3 - <<'PY'
import gzip, os, re, sys

# 判据设计（不写死任何个人 SSID / 口令）：
#  1) NetworkManager 的 WiFi 段："[wifi]" 段里出现 "ssid=" → 只有真实配置才这么写
#  2) ssid= 行后 6 行内出现 psk= → WiFi 口令（wpa_supplicant 文档示例不带这个结构）
#  3) 私钥：头 + 换行 + 至少 20 位 base64 正文；裸头不算（/usr/bin/ssh、libssh2 内置常量）
#  4) 本机连接公钥的随机尾段（运行期从 ~/.ssh/sy910_ed25519.pub 读取，不进仓库）
#  5) 可选：环境变量 SY910_SECRETS 指向文本文件（每行一个要额外警惕的串），
#     本地复检时把这次用过的 SSID/口令加进去，避免把隐私写进公开仓库。
PATTERNS = [
    ("NM WiFi 段", re.compile(rb"\[wifi\]\s*\n(?:[^\n]*\n){0,6}ssid=")),
    ("WiFi 口令", re.compile(rb"ssid=[^\n]*\n(?:[^\n]*\n){0,6}psk=")),
    ("私钥正文", re.compile(rb"-----BEGIN (?:OPENSSH|RSA|EC|DSA) PRIVATE KEY-----\\n[A-Za-z0-9+/=]{20,}")),
    ("应用层残留", re.compile(rb"Tesla Sentry F50|tsf-check\.sh|sentry-viewer|/opt/tesla-sentry")),
]
pubf = os.path.expanduser("~/.ssh/sy910_ed25519.pub")
if os.path.isfile(pubf):
    try:
        parts = open(pubf).read().split()
        if len(parts) >= 2:
            PATTERNS.append(("本机公钥", re.compile(re.escape(parts[1][-40:].encode()))))
            print("  已加入本机连接公钥作为判据")
    except Exception:
        pass
secrets = os.environ.get("SY910_SECRETS")
if secrets and os.path.isfile(secrets):
    for line in open(secrets, encoding="utf-8", errors="ignore"):
        k = line.strip()
        if len(k) >= 4:
            PATTERNS.append(("自定义:" + k[:3] + "***", re.compile(re.escape(k.encode()))))
    print("  已加入 SY910_SECRETS 中的自定义判据")

OVERLAP = 4096
rc = 0
for path in ["images/boot.img.gz", "images/root.img.gz"]:
    hits = set()
    with gzip.open(path, "rb") as f:
        prev = b""
        while True:
            buf = f.read(1 << 22)
            if not buf:
                break
            chunk = prev + buf
            for name, pat in PATTERNS:
                if name not in hits and pat.search(chunk):
                    hits.add(name)
            prev = chunk[-OVERLAP:]
    if hits:
        print("  [FAIL] " + path + " 命中: " + str(sorted(hits))); rc = 1
    else:
        print("  [PASS] " + path + " 未发现 WiFi 配置 / 口令 / 私钥 / 本机公钥 / 应用层残留")
sys.exit(rc)
PY
[ $? -eq 0 ] || RC=1

echo "================ 6. 与清单比对 ================"
if [ -f MANIFEST.md5 ] && command -v md5 >/dev/null; then
    while read -r sum f; do
        case "$sum" in \#*|'') continue ;; esac
        got=$(md5 -q "$f" 2>/dev/null || md5sum "$f" | cut -d' ' -f1)
        [ "$got" = "$sum" ] && pass "$f md5 匹配" || fail "$f md5 不匹配"
    done < MANIFEST.md5
else
    info "跳过（无 MANIFEST.md5 或无 md5 命令）"
fi

echo
if [ $RC -eq 0 ]; then echo "${GRN}全部通过：镜像可安全刷入${NC}"; else echo "${RED}存在失败项，请勿刷入${NC}"; fi
exit $RC
