# 发布步骤（GitHub）

镜像不进 Git（约 900MB，会被拒绝且没必要），只走 Release。仓库里只放底包脚本、文档、DTB 与补丁。

## 1. 目标结构

```
Armbian-SY910/
├── README.md              # 首页说明
├── LICENSE                # MIT（原创部分）
├── NOTICE.md              # 第三方固件版权与使用边界
├── flash.sh               # 一键刷机
├── check-image.sh         # 刷机前离线自检（L1~L3 + 隐私 + 清单）
├── MANIFEST.md5           # md5 清单（镜像/工具/DTB）
├── MANIFEST.sha256        # 解压流 sha256（分区级）
├── .gitignore             # 忽略 images/、zip 与临时文件
├── docs/
│   ├── 刷机指南.md
│   ├── 改造记录.md
│   ├── 镜像校验.md         # L1~L5 校验 + 隐私清零方法
│   ├── RELEASE.md         # Release 文案，直接复制粘贴
│   └── UPLOAD.md          # 本文件
├── dtb/                   # fix25 / fix29 / fix30 / fix31（dts + dtb）
├── patches/               # 5G 驱动/regdom、LED、SSH 首启补丁
├── scripts/               # 导出、导出前审计
├── tools/                 # rkdeveloptool + SPL loader
└── images/                # 只在本地，被 git 忽略，仅用于上传 Release
    ├── boot.img.gz        # 95MB
    └── root.img.gz        # 764MB
```

## 2. 初始化并推送

```bash
cd Armbian-SY910

git init
git add -A
git status                      # 确认 images/ 没被 add 进来

git commit -m "SY910 (RK3528) Armbian 镜像与刷机脚本 v1.0"
git branch -M main

# 先在 GitHub 建好空仓库（不要勾选 README / .gitignore / LICENSE）
git remote add origin https://github.com/<你的GitHub账号>/Armbian-SY910.git
git push -u origin main
```

本机实际用的是 HTTPS + gh token（SSH 未配密钥会 `Permission denied (publickey)`）：

```bash
gh auth setup-git
git remote set-url origin https://github.com/<你的GitHub账号>/Armbian-SY910.git
```

若推送大文件报错，检查 `.gitignore` 是否生效：

```bash
git check-ignore -v images/root.img.gz    # 应输出 .gitignore 命中行
```

## 3. 建 Release 上传镜像

网页版：仓库页 → **Releases** → **Draft a new release**

- Tag：`Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`
- Title：`SY910 Armbian 镜像 · Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203`
- 说明：直接复制 `docs/RELEASE.md` 的正文
- 附件：拖入 `images/boot.img.gz` 和 `images/root.img.gz`

命令行（需装 `gh` 并已 `gh auth login`）：

```bash
gh release create "Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203" \
  images/boot.img.gz images/root.img.gz \
  --title "SY910 Armbian 镜像 · Armbian26.11trunk+k6.12.81-ophub-sy910-v1.0.2-build20261203" \
  --notes-file docs/RELEASE.md
```

> GitHub 单文件上限 2GB，两个文件都远低于此，无需分卷。上传 764MB 在普通宽带上要几分钟。

## 3.5 已发布的版本（发布历史）

| 版本 | 状态 | 说明 |
|---|---|---|
| `v1.0.2-build20261203` | **当前** | fix31 DTB（HUB 复位改 hog）、`cfg80211` 固定 CN、6914 B 原厂 ini、去调试符号 5G 模块；镜像文件级更新并重压 |
| `v1.0.1-build20261120` | 旧版历史 | 事件驱动 LED、重建的 5G 模块、首启 SSH 主机密钥修复；新库不再上传旧附件 |
| `v1.0.0-build20261120` | 旧版历史 | 旧轮询 LED，且首启缺主机密钥；新库不再上传旧附件 |

新库只发布 v1.0.2；v1.0.0/v1.0.1 的旧附件不随新库上传，只在文档里保留版本记录。

## 4. 发布前自检

`check-image.sh` 随仓库提供，做深度扫描；`verify.sh` 是本地旧版清单比对脚本。等价的手工命令如下：

```bash
# 1) 清单校验 + 镜像自检（在仓库根目录执行）
md5sum -c MANIFEST.md5

# 2) 镜像长度校验（必须正好 7096745472）
gunzip -c images/root.img.gz | wc -c

# 3) 仓库本身不能带任何 WiFi 配置/口令（应无输出）
grep -rInE "ssid=|psk=|wifi.*password" --include="*.md" --include="*.sh" \
  --exclude-dir=images --exclude-dir=.git . || echo "干净"

# 3b) 想把这次用过的 SSID/口令也纳入复检，写到仓库外的一个文件再指定给它
echo "本机SSID" > /tmp/sy910-secrets.txt   # 每行一个
SY910_SECRETS=/tmp/sy910-secrets.txt ./check-image.sh   # 脚本随仓库提供，清单不进仓库

# 4) 确认仓库里没有私钥
grep -rIl "BEGIN OPENSSH PRIVATE KEY" --exclude-dir=.git . || echo "干净"
```

## 5. 发布后

- 在 README 的「快速开始」里把 Release 链接补成实际地址
- 首页 About 填一句：`RK3528 SY910 小盒刷 Armbian 的镜像与脚本`
- Topics 建议：`armbian`、`rockchip`、`rk3528`、`sy910`、`linux`、`sbc`

## 6. 转为公开（Public）前必须做的检查

私有期间只有自己能看到，仓库一转公开，**git 历史、每个 diff、Release 附件**都会立刻对所有人可读，删是删不掉的。

1. **历史脱敏（当前未完成）**：`git log --all -p | grep -iE "psk=|ssid=|password|BEGIN .*PRIVATE KEY"` 必须为空。此本地仓库的早期提交里仍有 SSID 字面量（口令已写成 redacted），且没有可回滚的 bundle。**开源前不要直接推送现有历史**；推荐用当前工作树新建干净仓库，或先做 `git filter-repo --replace-text` 再强推。
2. **旧对象仍在 GitHub 上**：force push 后，旧提交通过 API 按 SHA 仍可读取（`gh api repos/<owner>/<repo>/commits/<旧sha>`），私有期无害，公开后就是泄漏。两种处理：
   - **推荐**：转公开前把仓库删掉、用本地当前工作树重新建一个公开库再推（约 10 分钟）
   - 或者联系 GitHub Support 清理不可达对象与缓存视图
3. **固件版权**：Release 里的镜像含 `wcnmodem.bin`、`bt_configure_pskey.ini` 等 Unisoc / 原厂文件。仓库代码走 MIT 没问题，但**公开发布厂商固件**存在被投诉的现实风险。三个选项：
   - 保持现状，只在 `NOTICE.md` 声明"仅个人研究、请勿商用"（风险自担）
   - 公开仓库只放底包脚本与文档，镜像走 Release；在 `NOTICE.md` 和 Release 说明里写清第三方固件边界
   - 另做一个不含厂商固件的"代码版"镜像（WiFi/蓝牙不可用，等于废掉主要卖点，不建议）
4. **LICENSE / NOTICE**：MIT 只覆盖原创脚本与文档；`NOTICE.md` 必须保留，明确第三方边界。
5. **截图与日志**：`docs/images/` 里的截图已隐去 IP；新增截图前先打码（主机名、IP、BSSID、路由器型号）。
6. **Release 附件复检**：公开前用仓库自带的 `check-image.sh` 再扫一次镜像，确认无 WiFi 配置（本项目已擦到空闲块与 journal 区）；扫描方法见 `docs/镜像校验.md`。

