#!/usr/bin/env bash
#
# 整理产物：清杂项 -> 按平台重命名 -> 重算校验和 -> 生成 Release 说明
# 用法: organize.sh <platform>
#
# 依赖环境变量:
#   GITHUB_WORKSPACE GITHUB_ENV BRANCH WRT_HASH
#   Firmware_Name FILE_DATE KERNEL_VERSION(可选) GITHUB_RUN_NUMBER
#
set -euo pipefail
shopt -s nullglob globstar

PLATFORM="${1:?用法: organize-test.sh <platform>}"

: "${GITHUB_ENV:?GITHUB_ENV 未设置}"
: "${GITHUB_WORKSPACE:?GITHUB_WORKSPACE 未设置}"
: "${BRANCH:?BRANCH 未设置}"
: "${WRT_HASH:?WRT_HASH 未设置}"
: "${Firmware_Name:?Firmware_Name 未设置}"
: "${FILE_DATE:?FILE_DATE 未设置}"

# 定位 target 输出目录
TARGET_GLOB="${GITHUB_WORKSPACE}/openwrt/bin/targets/*/*/"
TARGET_DIRS=( ${TARGET_GLOB} )
if [[ ${#TARGET_DIRS[@]} -ne 1 ]]; then
  echo "::error::期望恰好一个产物目录，实际 ${#TARGET_DIRS[@]} 个：${TARGET_DIRS[*]}" >&2
  exit 1
fi
TARGET_DIR="${TARGET_DIRS[0]}"
echo "==> 固件源目录: ${TARGET_DIR}"

# 统一 artifact 输出根目录
ARTIFACT_ROOT="${GITHUB_WORKSPACE}/artifact"
FIRMWARE_OUT="${ARTIFACT_ROOT}/firmware"
PACKAGE_OUT="${ARTIFACT_ROOT}/package"
BUILDINFO_OUT="${ARTIFACT_ROOT}/buildinfo"

rm -rf "${ARTIFACT_ROOT}"
mkdir -p "${FIRMWARE_OUT}" "${PACKAGE_OUT}" "${BUILDINFO_OUT}"

# 复制固件文件
find "${TARGET_DIR}" -maxdepth 1 -type f -exec cp -t "${FIRMWARE_OUT}" {} +
# 复制 apk 包
find "${GITHUB_WORKSPACE}/openwrt/bin/packages" -type f -name "*.apk" -exec cp -t "${PACKAGE_OUT}" {} +
# buildinfo / manifest
find "${TARGET_DIR}" -maxdepth 1 -type f \( -name "*.buildinfo" -o -name "*.manifest" \) -exec cp -t "${BUILDINFO_OUT}" {} +

# 复制 .config、feeds.conf.default
cp -f "${GITHUB_WORKSPACE}/openwrt/.config" "${BUILDINFO_OUT}/${Firmware_Name}.info"
cp -f "${GITHUB_WORKSPACE}/openwrt/.config" "${FIRMWARE_OUT}/${Firmware_Name}.info"
cp -f "${GITHUB_WORKSPACE}/openwrt/feeds.conf.default" "${BUILDINFO_OUT}/"

# 进入固件目录做清理、重命名
cd "${FIRMWARE_OUT}" || exit 1

# 不需要上传的杂项
rm -f ./*.buildinfo ./*.json ./*.manifest ./sha256sums
rm -rf ./packages

# 平台规则
PREFIX=""
case "${PLATFORM}" in
  x86-64)
    rm -f ./*.bin
    ;;
  allwinner)
    PREFIX="sunxi-cortexa53-"
    ;;
  rockchip|rk3568)
    rm -f ./*.bin
    PREFIX="rockchip-armv8-"
    ;;
  mt7621)
    PREFIX="ramips-mt7621-"
    ;;
  filogic)
    rm -f ./*uboot.fip ./*gpt.bin ./*preloader.bin ./*recovery.itb ./*kernel.bin ./*factory.bin
    PREFIX="mediatek-filogic-"
    ;;
  *)
    echo "::warning::未知平台 ${PLATFORM}，只做清理不做前缀移除"
    ;;
esac

# 第一步：把 openwrt / immortalwrt 替换成自定义名称+日期
for f in *; do
  [[ -f $f ]] || continue
  new="${f//openwrt/${Firmware_Name}${FILE_DATE}}"
  new="${new//immortalwrt/${Firmware_Name}${FILE_DATE}}"
  if [[ $new != "$f" ]]; then
    mv -v -- "$f" "$new"
  fi
done

# 第二步：去掉平台前缀
if [[ -n ${PREFIX} ]]; then
  for f in *; do
    [[ -f $f ]] || continue
    new="${f//${PREFIX}/}"
    if [[ $new != "$f" ]]; then
      mv -v -- "$f" "$new"
    fi
  done
fi

# 重算 sha256sums
{
  for f in *; do
    [[ -f $f ]] || continue
    [[ $f == "sha256sums" ]] && continue
    read -r sum _ < <(sha256sum -- "$f")
    printf '%s *%s\n' "$sum" "$f"
  done
} > sha256sums

# 输出给后续步骤
echo "FIRMWARE=${FIRMWARE_OUT}" >> "${GITHUB_ENV}"

# 生成 release.txt
case "${PLATFORM}" in
  x86-64)    TITLE="X86-64 平台" ;;
  allwinner) TITLE="Allwinner 平台" ;;
  rockchip)  TITLE="Rockchip 平台" ;;
  rk3568)    TITLE="Rockchip RK3568 平台" ;;
  mt7621)    TITLE="ramips MT7621 平台" ;;
  filogic)   TITLE="MTK Filogic 平台" ;;
  *)         TITLE="${PLATFORM} 平台" ;;
esac

{
  echo "🎉 ${TITLE}"
  echo
  echo "- 源码分支：\`${BRANCH}\`（${WRT_HASH}）"
  if [[ -n "${KERNEL_VERSION:-}" ]]; then
    echo "- 内核版本：\`${KERNEL_VERSION}\`"
  fi
  echo "- 默认 IP：\`192.168.8.1\`"
  echo "- 构建时间：$(date '+%Y-%m-%d %H:%M %Z')（run #${GITHUB_RUN_NUMBER}）"
  echo
  echo "> 产物已去掉平台前缀，校验和见 \`sha256sums\`。"
} > "${GITHUB_WORKSPACE}/release.txt"

echo "==> 固件产物清单: ${FIRMWARE_OUT}"
ls -lh "${FIRMWARE_OUT}"
echo "✅ organize.sh 完成"
