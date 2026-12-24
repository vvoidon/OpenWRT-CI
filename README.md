# 京东云 RE-CS-08 固件

基于 [VIKINGYFY/OpenWRT-CI](https://github.com/VIKINGYFY/OpenWRT-CI)，使用 ImmortalWrt `owrt` 分支，提供 RE-CS-08 固件和配套 APK 软件源。

[固件下载](https://github.com/vvoidon/OpenWRT-CI/releases) · [软件源](https://vvoidon.github.io/OpenWRT-CI/)

默认管理地址：`192.168.10.1`，默认无密码，首次登录后请设置密码。

## 使用

1. 配置 Actions Secret `APK_SIGNING_KEY`，内容为与 `config/public-key.pem` 匹配的 EC 私钥 PEM 文本。请勿提交私钥。
2. 将仓库 Pages 的 Source 设置为 **GitHub Actions**。
3. 在 **Actions → JDCloud RE-CS-08 → Run workflow** 启动构建。`force=true` 强制完整构建，`false` 按源码变化决定是否构建。

每天北京时间 04:00 自动检查更新，GitHub 调度可能延迟。用户态包符合条件时增量更新软件源，失败则回退完整构建。可选软件源包失败时跳过，固件必需包和发布检查仍须成功；跳过清单见 Release 附件 `package-failures.json`。

软件源更新不会自动更新设备上的包。软件源与固件仅保留最新版本，旧固件的软件包可用性不作保证，kmod 必须匹配内核 ABI。`build-baseline*` 仅供 CI 使用，不是刷机文件。

## 工作流

- [调度与增量构建](.github/workflows/re-cs-08.yml) 检查源码和构建输入。仅修改 README 或测试时仍会运行检查，上游无相关变更时跳过编译。手动强制构建不受影响。
- [完整构建](.github/workflows/build-firmware.yml) 在安装编译依赖前，按顺序在临时 Git 索引中预检设备源码补丁，失败时标出补丁和上游版本。通过后生成固件和增量基线。两种构建都使用临时密钥，固件只安装固定的发布公钥和上游公钥。
- [签名与发布](.github/workflows/publish.yml) 在独立运行器上验证临时签名、换签并重建索引。包内容哈希、版本或依赖发生变化时停止发布。Pages 验证通过后，完整构建才会更新 Release。上传时最多并行传输两个附件，失败后最多重试五次。重跑同一发布任务会复用草稿，跳过 SHA-256 匹配的附件，全部校验通过后才公开。

`source-state.txt` 中的 `ci` 行记录 `config/`、`patches/`、`scripts/`、`.github/workflows/`、`.github/actions/` 和 `.gitattributes` 的 Git 树条目哈希。首次从旧格式迁移会完整构建一次。

签名工具的版本和 SHA-256 固定在 `scripts/install-signing-tool.sh`。更换发布密钥时，须同步更新 Secret 和公钥并完整构建。旧固件不会自动信任新公钥。

## 配置

- `config/re-cs-08.config`：设备配置
- `config/re-cs-08-kernel.config`：内核配置
- `config/packages.config`：软件包选择
- `config/external-packages.list`：外部插件来源

本地检查：`python3 -B -m unittest discover -s tests -v`。构建日志和失败详情见 Actions 及其报告附件。
