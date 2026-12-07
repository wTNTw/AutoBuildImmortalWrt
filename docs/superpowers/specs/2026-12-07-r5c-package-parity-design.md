# R5C 补齐现机软件包并自动更新 Nikki / Mihomo

目标：在 `feat/maofan-istoreenhance` 修补实机与过往测试镜像的差异。正常构建仍用现有 Rockchip ImageBuilder，不改 `master`、不覆盖 Release、不刷机。

## 补包

R5C 从目标固件对应的 ImmortalWrt 源安装 `iptables-mod-nfqueue`、`kmod-ipt-nfqueue`、`kmod-nfnetlink-queue`、`kmod-nft-queue`、`bpftool-minimal`、`dosfstools`、`exfat-fsck`、`exfat-mkfs`、`kmod-fs-msdos`、`kmod-nls-cp932`、`kmod-nls-cp936`、`kmod-nls-cp950`。构建后逐一检查实际 manifest。设备上已有两条 NFQUEUE 规则；保留驱动和工具并不改变现有规则配置。

## Nikki 与 Mihomo 版本

- 每次构建分别查 Nikki 官方与 MetaCubeX Mihomo 最新正式 Release；不启用预发行版、不执行第三方旧 `.run`、不回退历史版本。校验 GitHub Release 提供的 SHA256。
- 使用 Nikki 官方 `aarch64_generic / openwrt-25.12` 资产内的 `nikki`、`luci-app-nikki`、`luci-i18n-nikki-zh-cn`，不拿它附带的旧 Mihomo 或 alpha。把 MetaCubeX 官方 Linux arm64 稳定二进制用现有 SDK 打成独立原生 APK `mihomo`，在 `/usr/bin/mihomo` 提供命令，与现机包名一致。保留所需运行时与内核依赖。
- 把这四个包和 MaoFan 包放进同一个构建期签名本地源；由 ImageBuilder 安装，不再用 Nikki 的首启 APK 安装、软链修补或网络下载。网络向导、分区扩容与 iStore 增强流程维持原样。
- 把两边实际 Release tag、下载摘要和包版本写入测试产物；缺包、校验失败、格式错误、依赖不满足、manifest 没有请求版本时构建失败。最新版本指每次发起构建时 upstream 的正式发布，不是路由器自动更新。

## 验收

脚本测试验证 Release 资产名、仅收集所需 APK、包名/版本检查与禁止 Release 发布。运行 25.12.1、NanoPi R5C 的独立测试分支 CI；核对 12 个恢复包、四个 Nikki/Mihomo 包和既有 MaoFan/iStore 增强仍在 manifest。核实 Release 步骤跳过。测试产物不声称已验证真机首启或配置迁移。
