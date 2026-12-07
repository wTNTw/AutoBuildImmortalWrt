# R5C Package Parity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将现机缺失的包补入 R5C，并保证每次构建安装官方最新正式 Nikki 与独立 Mihomo。

**Architecture:** 重用 SDK 和签名本地 APK 源，构建期安装四个代理相关包，移除旧的 `.run` 和 Nikki 首启安装。检查镜像包名和精确版本，并保留只有 `master` 可更新 Release 的限制。

**Tech Stack:** Bash、jq、ImmortalWrt SDK、ImageBuilder、apk-tools 3、GitHub Actions。

---

### Task 1: 测试并准备官方 Release 包

- [ ] 修改 `tests/test-rockchip-addons.sh`：稳定 Release 只接受唯一且带 SHA256 的目标架构资产，忽略旧核心和非中文包；失败时不得留下可使用的包仓库；检查 manifest 中恢复包的精确包名和 Nikki/Mihomo 的精确版本。先跑测试确认失败。
- [ ] 在 `rockchip/addons25.sh` 加入 `select_stable_asset`、`extract_nikki_packages`、`verify_addon_versions` 和恢复包名数组。
- [ ] 将 `rockchip/build-maofan.sh` 改为 `rockchip/build-addons25.sh`：对所有 Rockchip 构建解析两方最新正式 Release，校验后提取 Nikki 的三个原生 APK；用 `rockchip/mihomo/Makefile` 将官方 arm64 二进制包装成独立 `mihomo` APK。仅 R5C 编译 MaoFan，使用同一 SDK、签名和索引。输出 `proxy-versions.manifest` 与 `proxy-build.txt`。
- [ ] 再跑 `bash tests/test-rockchip-addons.sh`，运行 shell 语法检查并查各二进制和包资产确实存在。

### Task 2: 镜像、CI 和测试产物

- [ ] 修改 `rockchip/build25.sh`：使用新的只读仓库，安装 Nikki/Mihomo，R5C 加入 12 个恢复包和现有 MaoFan。移除旧 Nikki `.run` 路径；`verify_addon_manifest` 和 `verify_addon_versions` 在 `make image` 后运行。
- [ ] 在 `files/etc/uci-defaults/99-custom.sh` 删除 Nikki 首启安装和修复软链段，保留其他插件、不修改现有 UCI 数据。
- [ ] 修改 `.github/workflows/build-rockchip-25.12.x.yml`：生成并挂载统一仓库，将 `proxy-build.txt` 加入测试产物，不改变 Release 分支保护。更新 README 并运行测试、`bash -n` 和 `git diff --check`。
- [ ] 提交并推送 `feat/maofan-istoreenhance`，手动构建 25.12.1 NanoPi R5C，验证现有 `Autobuild` Release 不变。
- [ ] 核对成功构建的实际 manifest、两个上游 tag 和测试下载；未刷机，不合并。
