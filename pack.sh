#!/bin/bash
# Check the Lean artifacts, then reuse the original board's ext2 creator and the
# independently verified 16 GB resize/permission checks. Never write a device.
set -euo pipefail
umask 022
cd "$(dirname "$0")"
base=$PWD
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
images=$base/lede/bin/targets/rockchip/armv8
host=$base/lede/staging_dir/host/bin
mk=$host/mkimage
profile=toybrick_tb-rk3399prod
shopt -s nullglob
normal=("$images"/*"-$profile-kernel.bin")
rescue=("$images"/*"-$profile-initramfs-kernel.bin")
rootfs=("$images"/*"-$profile-squashfs-rootfs.img")
manifest=("$images"/*"-$profile.manifest")
version=$(python3 -B scripts/ci.py kernel)
configs=("$base"/lede/build_dir/target-aarch64*/linux-rockchip_armv8/"linux-$version"/.config)
for group in normal rescue rootfs manifest configs; do
  declare -n arr=$group
  [[ ${#arr[@]} == 1 ]] || { echo "Expected one $group, found ${#arr[@]}"; exit 1; }
  unset -n arr
done
for key in DWMAC_ROCKCHIP MMC_SDHCI_OF_ARASAN MMC_BLOCK SQUASHFS EXT4_FS OVERLAY_FS BLK_DEV_LOOP USB_DWC3_DUAL_ROLE PHY_ROCKCHIP_TYPEC TYPEC_FUSB302 ARM_RK3399_DMC_DEVFREQ_ROUND_PROBE_ONLY DRM_ROCKCHIP ROCKCHIP_DW_HDMI; do
  grep -Fxq "CONFIG_$key=y" "$configs" || { echo "Kernel option missing: $key"; exit 1; }
done
for pkg in opkg sing-box luci-app-passwall2 kmod-nft-tproxy kmod-tun firewall4 e2fsprogs; do
  grep -E "^$pkg - " "$manifest" || { echo "Missing package $pkg"; exit 1; }
done
[[ $(stat -c %s "$rootfs") == 134217728 && $(od -An -tx1 -N4 "$rootfs" | tr -d ' \n') == 68737173 ]]
dest=$base/verified-lean-sysupgrade
mode=local
if [[ ${TB_KEY_ACTION:-} == public-only ]]; then
  dest=$base/signing-request
  mode=request
fi
[[ ! -e $dest && ! -L $dest ]]
tmp=$(mktemp -d "$base/.pack.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
for fit in "$normal" "$rescue"; do
  "$mk" -l "$fit" > "$tmp/$(basename "$fit").txt"
  cfg=$(fdtget "$fit" /configurations default)
  kernel=$(fdtget "$fit" "/configurations/$cfg" kernel)
  fdt=$(fdtget "$fit" "/configurations/$cfg" fdt)
  [[ $(fdtget "$fit" "/images/$kernel" arch) == arm64 ]]
  [[ $(fdtget -t x "$fit" "/images/$kernel" load) == 280000 ]]
  [[ $(fdtget -t x "$fit" "/images/$kernel" entry) == 280000 ]]
  [[ $(stat -c %s "$fit") -le 134217728 ]]
  fdtget -t bx "$fit" "/images/$fdt" data | python3 -c 'import sys; sys.stdout.buffer.write(bytes(int(x,16) for x in sys.stdin.read().split()))' > "$tmp/board.dtb"
  [[ $(fdtget "$tmp/board.dtb" / model) == 'Toybrick TB-RK3399ProD' ]]
  [[ $(fdtget "$tmp/board.dtb" / compatible) == 'rockchip,rk3399pro-toybrick-prod rockchip,rk3399pro' ]]
done
[[ $(stat -c %s "$normal") -lt 33554432 ]]
mkdir -p "$tmp/out/openwrt" "$tmp/.work"
ln -s "$base/lede" "$tmp/.work/openwrt"
cp "$rootfs" "$tmp/out/openwrt/rootfs.img"
(cd inputs && sha256sum -c ../BOARD.sha256)
bash inputs/scripts/make-boot-linux.sh "$normal" "$mk" "$tmp/out/openwrt/boot_linux.img"
bash scripts/pack-16g.sh "$tmp" "$tmp/checked"
cp "$manifest" "$tmp/checked/packages.manifest"
cp "$configs" "$tmp/checked/linux.config"
cp lede/.config "$tmp/checked/lean.full.config"
cp "$tmp"/*.txt "$tmp/checked/"
bash upgrade/sign.sh "$tmp/checked" "$mode"
(cd "$tmp/checked" && sha256sum -c SHA256SUMS)
mv -T "$tmp/checked" "$dest"
echo "${dest##*/}: static checks only; not tested on the physical board."
