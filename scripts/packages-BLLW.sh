#!/usr/bin/env bash
#
# 处理 feeds 里的插件，并克隆需要覆盖/新增的第三方插件
# 必须在 openwrt 源码根目录执行（build.yml 已保证）
#
set -euo pipefail

clone() {
  local url="$1" dir="$2"
  shift 2
  echo "==> clone ${url} -> ${dir}"
  git clone --depth 1 "$@" "$url" "$dir"
}

echo "==> 删除 feeds 中要被覆盖的插件"
rm -rf feeds/packages/net/mosdns
rm -rf feeds/packages/net/adguardhome
rm -rf feeds/packages/net/{xray-core,v2ray-geodata,sing-box,chinadns-ng,dns2socks,hysteria,ipt2socks,microsocks,naiveproxy,shadowsocks-rust,shadowsocksr-libev,simple-obfs,tcping,v2ray-plugin,xray-plugin,geoview,shadow-tls,smartdns}
rm -rf feeds/luci/applications/{luci-app-mosdns,luci-app-passwall,luci-app-smartdns}
rm -rf feeds/luci/applications/luci-app-adguardhome

echo "==> 克隆依赖插件"
# passwall 的依赖包（xray-core / sing-box / hysteria / geoview ...）
clone https://github.com/Openwrt-Passwall/openwrt-passwall-packages.git package/pwpage

mkdir -p package/small
pushd package/small > /dev/null

clone https://github.com/eamonxg/luci-theme-aurora.git luci-theme-aurora -b master
# clone https://github.com/gaobin89/luci-app-timecontrol.git luci-app-timecontrol -b js
# clone https://github.com/gdy666/luci-app-lucky.git luci-app-lucky -b main
# smartdns
# clone https://github.com/pymumu/luci-app-smartdns.git luci-app-smartdns -b master
# clone https://github.com/VIKINGYFY/packages.git VIKINGYFY-packages -b main
clone https://github.com/Openwrt-Passwall/openwrt-passwall.git luci-app-passwall -b main
clone https://github.com/Openwrt-Passwall/openwrt-passwall2.git luci-app-passwall2 -b main
clone https://github.com/fw876/helloworld.git luci-app-ssr-plus -b dev
clone https://github.com/sbwml/luci-app-mosdns.git luci-app-mosdns -b v5
clone https://github.com/muink/luci-app-netspeedtest.git luci-app-netspeedtest -b master
clone https://github.com/nikkinikki-org/OpenWrt-nikki.git luci-app-nikki -b main
clone https://github.com/nikkinikki-org/OpenWrt-momo.git luci-app-momo -b main
# clone https://github.com/QiuSimons/luci-app-daed.git luci-app-daed -b kix
# 流量监控（luci 前端 + bandix 核心包；核心是预编译二进制，按架构从 release 下载）
clone https://github.com/timsaya/luci-app-bandix.git luci-app-bandix -b main
clone https://github.com/timsaya/openwrt-bandix.git openwrt-bandix -b main
# 网盘（alist 的继任者，取代已失效的 aliyundrive-webdav）
# clone https://github.com/sbwml/luci-app-openlist2.git luci-app-openlist2 -b main

## MedyMa/luci-app
clone https://github.com/MedyMa/luci-app.git package/MedyMa-app
mv package/MedyMa-app/Luci-app/luci-app-adguardhome luci-app-adguardhome
rm -rf package/MedyMa-app

## kenzok8/small-package
clone https://github.com/kenzok8/small-package.git package/kenzok8-small-package
mv package/kenzok8-small-package/honk honk
mv package/kenzok8-small-package/luci-app-honk luci-app-honk
rm -rf package/kenzok8-small-package


popd > /dev/null

echo "==> 修补 helloworld 插件的源码包/依赖问题"
SSR_DIR="package/small/luci-app-ssr-plus"

# 1) simple-obfs：Makefile 里的 PKG_MIRROR_HASH 是「不含 libcork 子模块」时打包算出来的。
#    现在 download.mk 会把子模块一起打进源码包，哈希必然对不上，download 阶段直接失败。
#    删掉这一行：照常打包，只是不再校验那个过期的哈希。
if [ -f "${SSR_DIR}/simple-obfs/Makefile" ]; then
  sed -i '/^PKG_MIRROR_HASH/d' "${SSR_DIR}/simple-obfs/Makefile"
  # gcc 14 起「隐式函数声明 / 指针整型转换」直接算 error，2019 年的老代码放行成警告
  sed -i '/^PKG_INSTALL:=1$/a TARGET_CFLAGS += -Wno-error=implicit-function-declaration -Wno-error=int-conversion' \
    "${SSR_DIR}/simple-obfs/Makefile"
  echo "    simple-obfs: 已移除过期的 PKG_MIRROR_HASH，并放行 gcc14 的兼容性告警"
fi

# 2) xray-core：Build/Install 会调用 $(STAGING_DIR_HOST)/bin/upx 压缩 xray，
#    依赖由 UPX_HOST_MK 探测得来。runner 上 feeds 的 upx 5.0.1 虽然跑了 host-compile，
#    却没有任何产物（staging_dir/host/bin/upx 不存在），于是 xray 装包时报
#    "upx: No such file or directory" -> Error 127。
#    清空 UPX_HOST_MK：不再依赖 upx/host，也不再调用 upx（xray 不压缩，体积略大）。
if [ -f "${SSR_DIR}/xray-core/Makefile" ]; then
  sed -i 's|^UPX_HOST_MK:=.*|UPX_HOST_MK:=|' "${SSR_DIR}/xray-core/Makefile"
  echo "    xray-core: 已禁用 upx 压缩（UPX_HOST_MK 置空）"
fi

echo "==> 清理悬空软链（feeds 目录已删除、又没有补回来的那些包）"
if [ -d package/feeds ]; then
  find package/feeds -xtype l -delete
fi
echo "悬空软链数量: $(find package/feeds -xtype l 2>/dev/null | wc -l)"

echo "✅ packages-BLLW.sh 完成"
