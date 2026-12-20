#!/bin/bash
# Only sign a checked USB image pair that includes this updater and public key.
set -euo pipefail
umask 077
base=$PWD
host=$base/lede/staging_dir/host/bin
out=$(realpath -e "${1:?checked output directory}")
name=lean-tb-rk3399prod-16g-sysupgrade.bin
[[ ! -e $out/$name && $EUID != 0 ]]
(cd "$out"; sha256sum -c SHA256SUMS)
tmp=$(mktemp -d "$out/.sign.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
ln -s "$out/boot_linux-32MiB.img" boot
ln -s "$out/rootfs.img" rootfs
[[ $(stat -Lc %s boot) == 33554432 && $(stat -Lc %s rootfs) == 134217728 ]]
"$host/unsquashfs4" -no-progress -d fs rootfs lib/upgrade/platform.sh lib/upgrade/toybrick.pub lib/preinit/79_move_config www/luci-static/resources/view/system/flash.js
for file in lib/upgrade/platform.sh lib/upgrade/toybrick.pub lib/preinit/79_move_config www/luci-static/resources/view/system/flash.js; do
  cmp "$base/lede/files/$file" "fs/$file"
done
cmp "$base/keys/firmware.pub" fs/lib/upgrade/toybrick.pub
printf '%s\n' '{"metadata_version":"1.1","compat_version":"1.0","supported_devices":["rockchip,rk3399pro-toybrick-prod"],"tb_layout":"tb-rk3399prod-16g-v1","version":{"dist":"Lean","target":"rockchip/armv8","board":"toybrick_tb-rk3399prod"}}' >meta
sha256sum boot rootfs meta >manifest
"$host/usign" -S -s "$base/keys/firmware.sec" -m manifest -x signature
"$host/usign" -V -p fs/lib/upgrade/toybrick.pub -m manifest -x signature
[[ $(wc -c <signature) -lt 512 && $(wc -l <signature) == 2 ]]
cat boot rootfs > "$name"
dd if=signature bs=512 count=1 conv=sync status=none >> "$name"
"$host/fwtool" -I meta "$name"
"$host/fwtool" -i extracted "$name"
cmp meta extracted
chmod 644 "$name"
mv "$name" "$out/"
(cd "$out"; sha256sum boot_linux-32MiB.img rootfs.img "$name" >SHA256SUMS; chmod 644 SHA256SUMS; sha256sum -c SHA256SUMS)
