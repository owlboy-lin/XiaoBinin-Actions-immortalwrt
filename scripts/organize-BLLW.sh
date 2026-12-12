#!/usr/bin/env bash
#
# 整理产物：分目录归档 firmware / package / buildinfo
# 用法: organize-test.sh <platform>
# 时间由脚本内部自动生成，格式 YYYYMMDD-HHMM
#
# 依赖环境变量: GITHUB_WORKSPACE / GITHUB_ENV / GITHUB_OUTPUT / BRANCH / WRT_HASH / KERNEL_VERSION(可选)
#
set -euo pipefail
shopt -s nullglob

PLATFORM="${1:?用法: organize-test.sh <platform>}"
# 内部生成时间：YYYYMMDD-HHMM
DATE1="$(date +"%Y%m%d-%H%M")"
FIRMWARE_NAME="BLLW-${PLATFORM}_${DATE1}"

: "${GITHUB_ENV:?GITHUB_ENV 未设置}"
: "${GITHUB_WORKSPACE:?GITHUB_WORKSPACE 未设置}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT 未设置}"

# 进入 openwrt 根目录
cd "${GITHUB_WORKSPACE}/openwrt"

# 创建归档目录
mkdir -p ./artifact/firmware
mkdir -p ./artifact/package
mkdir -p ./artifact/buildinfo

# 删除 targets 下的 packages 目录
find ./bin/targets/ -type d -name "packages" -exec rm -rf {} +

# 复制 targets 下所有文件到 firmware
while IFS= read -r -d '' f; do
  cp -f -- "$f" ./artifact/firmware/
done < <(find ./bin/targets/ -type f -print0)

# 复制 bin/packages 下 *.apk 到 package
while IFS= read -r -d '' f; do
  cp -f -- "$f" ./artifact/package/
done < <(find ./bin/packages/ -type f -name "*.apk" -print0)

# 复制 buildinfo / manifest 到 buildinfo
while IFS= read -r -d '' f; do
  cp -f -- "$f" ./artifact/buildinfo/
done < <(find ./bin/targets/ -type f \( -name "*.buildinfo" -o -name "*.manifest" \) -print0)

cp -f ./.config ./artifact/buildinfo/"${FIRMWARE_NAME}".info
cp -f ./.config ./artifact/firmware/"${FIRMWARE_NAME}".info
cp -f ./feeds.conf.default ./artifact/buildinfo/

# 进入 firmware 目录批量重命名
cd ./artifact/firmware/
echo "==> 开始重命名，前缀：${FIRMWARE_NAME}_"

# 各平台旧前缀映射
case "$PLATFORM" in
  BLLW-x86-64)
    OLD_PREFIX=""
    ;;
  BLLW-allwinner)
    OLD_PREFIX="sunxi-cortexa53-"
    ;;
  BLLW-rockchip|BLLW-rk3568)
    OLD_PREFIX="rockchip-armv8-"
    ;;
  BLLW-mt7621)
    OLD_PREFIX="ramips-mt7621-"
    ;;
  BLLW-filogic)
    OLD_PREFIX="mediatek-filogic-"
    ;;
  *)
    OLD_PREFIX=""
    echo "::warning::未知平台 ${PLATFORM}，直接添加前缀 ${FIRMWARE_NAME}_"
    ;;
esac

for f in *; do
  [ -f "$f" ] || continue
  if [[ -n "$OLD_PREFIX" && "$f" == *"$OLD_PREFIX"* ]]; then
    newname="${f//"$OLD_PREFIX"/"${FIRMWARE_NAME}_"}"
  else
    newname="${FIRMWARE_NAME}_${f}"
  fi
  mv -n -- "$f" "$newname"
done

# 重算 sha256sums
{
  for f in *; do
    [ -f "$f" ] || continue
    if [[ "$f" == "sha256sums" ]]; then continue; fi
    printf '%s *%s\n' "$(sha256sum -- "$f" | awk '{print $1}')" "$f"
  done
} > sha256sums

echo "FIRMWARE=$PWD" >> "$GITHUB_ENV"
echo "status=success" >> "$GITHUB_OUTPUT"

# 回到工作目录生成 release.txt
cd "${GITHUB_WORKSPACE}"
case "$PLATFORM" in
  BLLW-x86-64)    TITLE="X86-64 平台" ;;
  BLLW-allwinner) TITLE="Allwinner 平台" ;;
  BLLW-rockchip)  TITLE="Rockchip 平台" ;;
  BLLW-rk3568)    TITLE="Rockchip RK3568 平台" ;;
  BLLW-mt7621)    TITLE="ramips MT7621 平台" ;;
  BLLW-filogic)   TITLE="MTK Filogic 平台" ;;
  *)         TITLE="${PLATFORM} 平台" ;;
esac

{
  echo "🎉 ${TITLE}"
  echo
  echo "- 源码分支：\`${BRANCH}\`（${WRT_HASH:-unknown}）"
  if [ -n "${KERNEL_VERSION:-}" ]; then
    echo "- 内核版本：\`${KERNEL_VERSION}\`"
  fi
  echo "- 默认 IP：\`192.168.89.10\`"
  echo "- 构建时间：${DATE1}（run #${GITHUB_RUN_NUMBER}）"
  echo
  echo "> 产物归档至 artifact 目录，文件名前缀：${FIRMWARE_NAME}_，校验和见 firmware/sha256sums。"
} > "$GITHUB_WORKSPACE/release.txt"

echo "==> firmware 产物清单:"
ls -lh ./openwrt/artifact/firmware/
echo "✅ organize-BLLW.sh 完成"
