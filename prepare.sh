#!/usr/bin/env bash
# Fresh Linux workspace only. Keep the host umask correct from the first extraction.
set -euo pipefail
umask 022
cd "$(dirname "$0")"
root=$PWD
[[ $EUID != 0 && $(uname -sm) == 'Linux x86_64' && $root != *[[:space:]]* ]] || {
  echo 'Use a non-root Linux x86_64 shell and a path without whitespace.' >&2; exit 1;
}
for d in lede inputs feed-src probe; do
  [[ ! -e $d && ! -L $d ]] || { echo "Already exists: $d" >&2; exit 1; }
done
unset PYTHONOPTIMIZE
if [[ ${OFFLINE:-0} == 1 ]]; then
  : "${TB_BOARD_REPO:?Set TB_BOARD_REPO to a local Git checkout for offline inputs}"
  bash scripts/fetch.sh check
else
  bash scripts/fetch.sh fetch
fi
board_args=()
if [[ -n ${TB_BOARD_REPO:-} ]]; then board_args+=(--repo "$TB_BOARD_REPO"); fi
python3 scripts/board.py "${board_args[@]}"
mkdir lede feed-src probe
mkdir -p home logs
export HOME=$root/home
# Do not extract arbitrary matching files that were not in SOURCES.sha256.
extract() {
  local src
  src=$(awk -v prefix="archives/$1-" 'index($2,prefix)==1 {print $2}' SOURCES.sha256)
  [[ -f $src ]]
  tar -xzf "$src" --strip-components=1 -C "$2"
}
extract coolsnowwolf__lede lede
# Source archives have no .git. Supply getver.sh with the pinned LEDE revision.
python3 -B scripts/ci.py revision > lede/version
mkdir -p lede/dl
: > lede/feeds.conf
for feed in packages luci routing helloworld; do
  owner=coolsnowwolf
  if [[ $feed == helloworld ]]; then owner=fw876; fi
  mkdir "feed-src/$feed"
  extract "${owner}__${feed}" "feed-src/$feed"
  printf 'src-link %s %s/feed-src/%s\n' "$feed" "$root" "$feed" >> lede/feeds.conf
done
kernel="linux-$(python3 -B scripts/ci.py kernel)"
cp --reflink=auto "archives/$kernel.tar.xz" lede/dl/
tar -xJf "archives/$kernel.tar.xz" --strip-components=1 -C probe "$kernel"/drivers/{phy/rockchip,usb/dwc3,devfreq,pci/controller}
python3 port.py
cd lede
./scripts/feeds update -a >../logs/feeds.log 2>&1
./scripts/feeds install -a >>../logs/feeds.log 2>&1
cp ../lean.config .config
make defconfig >../logs/config.log 2>&1
grep -Fx '# CONFIG_USE_APK is not set' .config
for opt in PACKAGE_opkg SIGNED_PACKAGES SIGNATURE_CHECK TARGET_rockchip_armv8_DEVICE_toybrick_tb-rk3399prod LINUX_6_18 PACKAGE_sing-box PACKAGE_luci-app-passwall2; do
  grep -Fx "CONFIG_$opt=y" .config
done
