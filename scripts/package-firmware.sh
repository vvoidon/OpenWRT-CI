#!/usr/bin/env bash
set -euo pipefail
mkdir -p ./release/assets
cp -f .config "./release/assets/config-$WRT_CONFIG-$WRT_INFO-$WRT_BRANCH-$WRT_DATE.config"
cp -f release-keys/public-key.pem ./release/assets/public-key.pem
cp -f "$GITHUB_WORKSPACE/build-state/source-state.txt" ./release/assets/source-state.txt
cp -f "$GITHUB_WORKSPACE/build-state/source-coverage.json" ./release/assets/
cp -f "$GITHUB_WORKSPACE/build-state/release-validation.json" ./release/assets/
cp -f ./pages/repository-policy.json ./release/assets/
cp -f "$GITHUB_WORKSPACE/build-reports/package-failures.json" ./release/assets/
if [[ ${BUILD_BASELINE_READY:-false} == true ]]; then
  mv /mnt/openwrt-ci/build-baseline/build-baseline* ./release/assets/
else
  echo '::warning::Incremental baseline unavailable; future updates will fall back to full builds.'
fi

WRT_KVER=$(find ./bin/targets -type f -name '*.manifest' -exec grep -oP '^kernel - \K[\d.]+' {} \; | sort -u | paste -sd, -)
WRT_LIST=$(find ./bin/targets -type f -name '*.manifest' -exec grep -oP '^luci-(app|theme)[^ ]*' {} \; | sort -u | paste -sd' ' -)

while IFS= read -r -d '' file; do
  base=$(basename "$file")
  extension=${base#*.}
  name=$(sed -nE "s/^.*($WRT_TARGET.*)\..*$/\1/p" <<< "$base")
  [[ -n "$name" ]] || continue
  cp "$file" "./release/assets/$name-$WRT_INFO-$WRT_BRANCH-$WRT_DATE.$extension"
done < <(find "./bin/targets/$WRT_TARGET/$WRT_SUBTARGET" -maxdepth 1 -type f \
  \( -name '*re-cs-08*factory.bin' -o -name '*re-cs-08*sysupgrade.bin' -o -name '*.manifest' \) -print0)
[[ $(find ./release/assets -type f -name '*re-cs-08*.bin' | wc -l) -eq 2 ]]

echo "RE-CS-08-$WRT_DATE" > ./release/tag.txt
cat > ./release/body.md <<EOF
京东云 RE-CS-08 专用固件与同次构建的 APK 软件源。

源码：$WRT_REPO
分支：$WRT_BRANCH
提交：$WRT_HASH
构建输入指纹（Source-Fingerprint）：$SOURCE_FINGERPRINT

平台：$WRT_TARGET/$WRT_SUBTARGET
内核 ABI：$WRT_ABI
内核版本：$WRT_KVER
软件源包数（不代表固件预装数量）：
- 平台软件包：$WRT_TARGET_PACKAGE_COUNT
- 内核模块（kmod）：$WRT_KMOD_PACKAGE_COUNT
- 补充软件包：$WRT_CUSTOM_PACKAGE_COUNT
软件源策略：优先复用兼容的官方包，仅托管缺失/不兼容的包；详见 repository-policy.json
软件源更新策略：可安全识别的用户态包变化仅增量编译受影响包及反向依赖，不生成固件镜像；失败则完整构建。包版本号沿用上游。
可选软件源包下载或编译失败时跳过，清单见 package-failures.json；固件必需包与发布验证仍须成功。
构建基线：build-baseline*.part/json 仅供工作流恢复编译环境，不是刷机文件，也不计入 Pages 软件源体积。
发布前验证：APK 签名、公钥、内核 ABI、官方包兼容性、预装包完整性、Docker 安装及插件重装的依赖解析（模拟安装）

默认管理地址：$WRT_IP
默认登录密码：$WRT_PW
首次登录后请修改密码；保留配置升级时，以设备现有设置为准。

自建 APK 软件源：$WRT_APK_REPO
固件与自建软件源仅保留最新版本；旧固件的软件包可用性不作保证，kmod 必须匹配内核 ABI。
固件预装 LuCI 插件与主题（按实际构建清单生成，不含命令行工具、依赖库及翻译包）：
$WRT_LIST
EOF
