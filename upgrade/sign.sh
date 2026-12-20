#!/bin/bash
# Only sign a checked USB image pair that includes this updater and public key.
set -euo pipefail
umask 077
base=$PWD
host=$base/lede/staging_dir/host/bin
out=$(realpath -e "${1:?checked output directory}")
name=lean-tb-rk3399prod-16g-sysupgrade.bin
[[ ! -e $out/$name && ! -L $out/$name && $EUID != 0 ]]
mode=${2:-local}
case $mode in
  local) [[ $# -le 2 && -s keys/firmware.sec ]] ;;
  request|attach)
    [[ ! -e keys/firmware.sec && ! -L keys/firmware.sec ]] || { echo 'Keep private keys off this host' >&2; exit 1; }
    if [[ $mode == attach ]]; then
      [[ $# == 3 && -f $3 && ! -L $3 && -s $3 && $(stat -c %s "$3") -lt 512 ]]
      detached=$(realpath -e "$3")
    else
      [[ $# == 2 && ! -e $out/manifest && ! -e $out/meta ]]
    fi ;;
  *) exit 2 ;;
esac
for file in boot_linux-32MiB.img rootfs.img SHA256SUMS; do
  [[ -f $out/$file && ! -L $out/$file ]]
done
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
case $mode in
  request)
    cp -- manifest meta "$out/"
    echo 'UNSIGNED: verify both images and metadata offline before signing manifest.'
    exit 0 ;;
  attach)
    cmp meta "$out/meta"
    cmp manifest "$out/manifest"
    cp -- "$detached" signature ;;
  local) "$host/usign" -S -s "$base/keys/firmware.sec" -m manifest -x signature ;;
esac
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
