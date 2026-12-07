# MaoFan 与 iStore 增强固件集成 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 NanoPi R5C 的 25.12.x 固件预装 MaoFan 和 iStore 增强，不自动切换主题、不覆盖 Release。

**Architecture:** 在 GitHub Actions runner 上用 ImmortalWrt SDK 产出 MaoFan APK 和签名索引，通过只读挂载把本地 APK 源交给现有 ImageBuilder。将 iStore 官方签名索引加入 ImageBuilder 的 repositories；验证包清单后上传测试 artifact。

**Tech Stack:** Bash、GitHub Actions、ImmortalWrt 25.12 SDK/ImageBuilder、apk-tools 3、OpenSSL。

---

### Task 1: MaoFan 源码选择与产物验证

**Files:** `rockchip/build-maofan.sh`, `tests/test-rockchip-addons.sh`

- [ ] 测试四个包完全齐备才接受；使用本地 fixture 验证空集、缺包和重复版本失败。测试模拟 GitHub 响应，验证默认正式版与手动 tag 分别解析到确切 commit。不在测试中重新下载整个 SDK。
- [ ] 实现 `rockchip/build-maofan.sh <25.12.x> <release-tag-or-empty> <output-directory>`。通过 `gh api repos/huladabang/luci-theme-maofan/releases/latest` 或对应的 `releases/tags/…` 取非草稿、非预发行版，并用 `gh api repos/huladabang/luci-theme-maofan/commits/<tag>` 取得提交。校验 tag/commit 格式，从 codeload 按 commit 取源码。SDK 从 `https://downloads.immortalwrt.org/releases/<version>/targets/rockchip/armv8/sha256sums` 得到与版本匹配的 `immortalwrt-sdk-...Linux-x86_64.tar.zst` 和 SHA256。将四个源码包放入 SDK `package/maofan/`，配置所需 feeds/选项后编译。只将唯一的四个 `.apk` 复制到输出目录；创建 `maofan-build.txt` 记录固件版本、tag、commit 和 APK 文件名。
- [ ] 用 SDK host `apk mkndx --allow-untrusted --sign <temporary-private-key> --output <output-directory>/packages.adb <the-four-apks>` 创建本地索引，OpenSSL 用 `prime256v1` 生成临时密钥；输出目录只保留公钥、索引、APK 和构建信息。若现有 ImageBuilder 确认不能使用签名索引，改用现有离线预置方案（保留原生 APK 与包管理登记）；不得降级成忽略 iStore 官方签名或执行上游在线安装脚本。
- [ ] 运行 `bash -n rockchip/build-maofan.sh` 和 `bash tests/test-rockchip-addons.sh`，确认先红后绿。

### Task 2: 镜像和测试发布

**Files:** `rockchip/build25.sh`, `.github/workflows/build-rockchip-25.12.x.yml`, `tests/test-rockchip-addons.sh`, `README.md`

- [ ] 先加镜像测试：构建必须请求 `maofan-data luci-app-maofan luci-theme-maofan maofan-stun app-meta-istoreenhance`，签名 iStore 配置保留 `all/store` 并按需扩展 `all/meta`、`all/nas_luci`、`aarch64_generic/nas`。非默认分支的 Release 步骤必须被跳过，artifact 缺包则失败。
- [ ] 在 workflow 增加可选 `maofan_tag`、MaoFan SDK 执行步骤、只读 `/opt/maofan-repo` 挂载和测试产物。对于 NanoPi R5C 配置，`build25.sh` 将 MaoFan 公钥放入 ImageBuilder 的 `keys/`，将 `/opt/maofan-repo/packages.adb` 追加到 `repositories` 并加入四个包；iStore 启用时同样加入 `app-meta-istoreenhance` 和三个额外签名索引。`make image` 成功后核对 `*.manifest` 的必需包名（iStore 元包、LuCI、语言、核心和 MaoFan 四项）。
- [ ] 限制 Release 步骤只在 `refs/heads/master` 执行；验证用分支只发布 GitHub Actions artifact，包含所选 R5C sysupgrade 文件、manifest 和 MaoFan 来源信息。
- [ ] 更新 README 说明选版本、artifact 下载、新增主题不自动切换。执行 `bash tests/test-rockchip-addons.sh`、`bash -n rockchip/build25.sh`、`git diff --check`，核对整份 diff。

### Task 3: R5C 端到端验证

- [ ] 经用户授权推送 `feat/maofan-istoreenhance`，手动触发 `Build 25.12.x Rockchip`：`profile=friendlyarm_nanopi-r5c`、`luci_version=25.12.1`、`enable_store=true`、`include_docker=yes`、`enable_pppoe=no`、`maofan_tag` 留空。
- [ ] 核对 GitHub Actions 中 SDK 编译、ImageBuilder 及 manifest 步骤，以及 Release 步骤确为 skipped。记录运行和 artifact 链接及 MaoFan 实际 tag/commit，明确未在真机刷写。未得到成功的镜像时如实报告阻塞。
