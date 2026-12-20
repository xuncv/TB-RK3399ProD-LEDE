#!/usr/bin/env bash
# Test both signing paths with disposable keys and tiny synthetic files, never a device.
set -euo pipefail
umask 077
[[ $EUID != 0 ]]
base=$PWD
host=$base/lede/staging_dir/host/bin
usign=$host/usign
scratch=$(mktemp -d /tmp/tb-sign-test.XXXXXXXX)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/builder/lede/staging_dir/host" "$scratch/offline"
cd "$scratch/builder"
ln -s "$host" lede/staging_dir/host/bin
ln -s "$base/upgrade" upgrade
ln -s "$base/feed-src" feed-src
mkdir keys request
printf '%s\n' CONFIG_TARGET_rockchip_armv8_DEVICE_toybrick_tb-rk3399prod=y CONFIG_PACKAGE_usign=y CONFIG_PACKAGE_fwtool=y >lede/.config
"$usign" -G -s ../offline/test.sec -p keys/firmware.pub
bash upgrade/install.sh public-only
[[ ! -e keys/firmware.sec ]]
# Synthetic ext magic and a small real SquashFS, padded to the updater's fixed sizes.
truncate -s 32M request/boot_linux-32MiB.img
printf '\x53\xef' | dd of=request/boot_linux-32MiB.img seek=1080 bs=1 conv=notrunc status=none
mksquashfs lede/files request/rootfs.img -noappend -no-progress -processors 1 -comp gzip >/dev/null
truncate -s 128M request/rootfs.img
(cd request && sha256sum boot_linux-32MiB.img rootfs.img >SHA256SUMS)
cp -a request local-pair
name=lean-tb-rk3399prod-16g-sysupgrade.bin
bash upgrade/sign.sh request request
[[ ! -e request/$name ]]
# Recreate the exact signing manifest in a separate directory.
(
  cd ../offline
  ln -s ../builder/request/boot_linux-32MiB.img boot
  ln -s ../builder/request/rootfs.img rootfs
  cp ../builder/request/meta .
  sha256sum boot rootfs meta >manifest
  cmp manifest ../builder/request/manifest
  "$usign" -S -s test.sec -m manifest -x approved.sig
  "$usign" -G -s other.sec -p other.pub
  "$usign" -S -s other.sec -m manifest -x other.sig
)
reject() {
  if bash upgrade/sign.sh request attach "$1" >reject.log 2>&1; then
    echo 'Unexpected acceptance' >&2; exit 1
  fi
  [[ ! -e request/$name ]]
}
reject ../offline/other.sig
printf 'modified' >>request/meta
reject ../offline/approved.sig
cp ../offline/meta request/meta
printf 'modified' >>request/manifest
reject ../offline/approved.sig
cp ../offline/manifest request/manifest
bash upgrade/sign.sh request attach ../offline/approved.sig
(cd request && sha256sum -c SHA256SUMS)
[[ ! -e keys/firmware.sec ]]
echo 'PASS detached signing, wrong key, changed metadata and changed manifest'
python3 upgrade/test.py request
# Only this disposable test fixture ever puts its throwaway secret on the builder.
cp ../offline/test.sec keys/firmware.sec
if bash upgrade/install.sh public-only >/dev/null 2>&1; then exit 1; fi
bash upgrade/install.sh
bash upgrade/sign.sh local-pair local
cmp "request/$name" "local-pair/$name"
echo 'PASS local and detached packages match; synthetic inputs only'
