# NanoPi R5C 固件集成 MaoFan 和 iStore 增强

## 目标与边界

- 保留现有 Rockchip 25.12 ImageBuilder 工作流，首个验证目标为 NanoPi R5C / ImmortalWrt 25.12.1；不改整机源码构建方式。
- 使用与固件版本及 `rockchip/armv8` 匹配的 ImmortalWrt SDK，从 MaoFan 上游源码构建原生 APK。默认每次构建选择 `huladabang/luci-theme-maofan` 最新正式 Release 的源码（不跟踪 `main`，不选预发行版）；可手动指定 Release tag 以回退。集成 `luci-theme-maofan`、`luci-app-maofan`、`maofan-data` 和源代码提供的 `maofan-stun`；不复用 `.ipk` 或在路由器上运行上游联网安装脚本。
- 预装 MaoFan 但保留当前主题选择；不强制替换 Argon 或现有 LuCI 配置。
- iStore 增强使用 iStore 发布的原生已签名 APK，不声称从源码编译其核心。安装 `app-meta-istoreenhance`，保留 iStore 商店入口，由 APK 解析核心、LuCI、语言包和 LinkEase 依赖。不替用户开启加速或修改 Docker 镜像源配置。
- 只生成验证用 GitHub Actions artifact。不覆盖 `Autobuild` Release，不修改或刷写路由器。

## 构建和发布方式

1. 增加独立的 MaoFan SDK 构建步骤。SDK 按工作流选定版本从官方 Rockchip 目录获取并核对 SHA256；每次构建把选定的 Release tag 解析为源码 commit，仅使用该 commit，并将 tag 和 commit 记录在日志和产物清单中。最新 Release 查询失败、缺少任一必需 APK、包版本不一致或编译失败时让构建失败，不静默换版本。
2. MaoFan 优先通过构建期签名本地 APK 源加入 ImageBuilder，保持软件包数据库可管理。如果该镜像工具无法读取签名本地索引，则使用现有第三方预置模式：编译出的 APK 随镜像打包、首启离线安装，运行时依赖在制作镜像时加入；在验收结果中注明实际交付方式。两种模式均不得在目标路由器上临时下载 MaoFan 包。
3. iStore 增强复用已有 iStore APK 公钥并追加官方 `all/meta`、`all/nas_luci`、`aarch64_generic/nas` 索引。只从官方源获取；缺包或签名校验失败时不产出成功镜像。
4. 试构建走独立分支，固件及包清单上传 Actions artifact；远程工作流必须防止该试构建写入现有 Release。其余设备、插件与日常发布保持原行为。

## 验收

- 脚本、工作流静态校验通过；用测试覆盖自动选择正式版本、手动指定 tag、缺组件停止和测试构建不发布的行为。
- R5C 的完整构建完成后核对 APK 清单和镜像交付路径：iStore 增强的四个包（元包、核心、LuCI、中文）齐全；MaoFan 四个原生 APK 已打入包清单，或经确认四个 APK 和离线首启安装脚本均在镜像中。
- 核查未加入强制切换主题、启用增强服务或改写 Docker 镜像源的自定义逻辑。只报告已执行的验证，不把产物验证当成真机验证。
