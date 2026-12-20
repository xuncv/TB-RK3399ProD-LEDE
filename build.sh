#!/bin/bash
set -euo pipefail
umask 022
cd "$(dirname "$0")"
base=$PWD
unset PYTHONOPTIMIZE
[[ $EUID != 0 && $(uname -sm) == 'Linux x86_64' && -f lede/.config ]] || {
  echo 'Prepare a non-root Linux workspace with bash prepare.sh first.' >&2; exit 1;
}
[[ ! -e verified-lean-sysupgrade && ! -L verified-lean-sysupgrade ]] || {
  echo 'Move verified-lean-sysupgrade/ out of the workspace before rebuilding.' >&2; exit 1;
}
case ${TB_KEY_ACTION:-} in
  init-key) [[ ! -e keys && ! -L keys ]] || { echo 'keys/ already exists; omit TB_KEY_ACTION.' >&2; exit 1; } ;;
  public-only)
    [[ -f keys/firmware.pub && -s keys/firmware.pub && ! -e keys/firmware.sec && ! -L keys/firmware.sec ]] || {
      echo 'Offline signing requires only keys/firmware.pub; keep the secret on the signer.' >&2; exit 1;
    }
    [[ ! -e signing-request && ! -L signing-request ]] || { echo 'Move the existing signing request first.' >&2; exit 1; }
    ;;
  '') [[ -s keys/firmware.pub && -s keys/firmware.sec ]] || { echo 'Restore keys/ or explicitly use TB_KEY_ACTION=init-key for a new installation.' >&2; exit 1; } ;;
  *) echo 'Unknown TB_KEY_ACTION.' >&2; exit 1 ;;
esac
export HOME=$base/home LANG=C.UTF-8 LC_ALL=C.UTF-8 PYTHONUTF8=1
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
mkdir -p "$HOME" logs
exec 9>build.lock
flock -n 9 || exit 2
exec >>logs/build.log 2>&1 </dev/null
stage=preflight
status() { printf '%s %s\n' "$(date -Is)" "$*" | tee "$base/status"; }
trap 'rc=$?; if (( rc != 0 )); then status "FAIL stage=$stage rc=$rc"; fi' EXIT
status "start user=$(id -un) umask=$(umask)"
(cd inputs && sha256sum -c ../BOARD.sha256)
cd lede
for sym in PACKAGE_opkg SIGNED_PACKAGES SIGNATURE_CHECK TARGET_rockchip_armv8_DEVICE_toybrick_tb-rk3399prod LINUX_6_18 TARGET_ROOTFS_SQUASHFS PACKAGE_kmod-nft-tproxy PACKAGE_sing-box SING_BOX_BUILD_UTLS SING_BOX_BUILD_QUIC PACKAGE_luci-app-passwall2 PACKAGE_luci-app-passwall2_Basic_Core_SingBox; do
  grep -Fxq "CONFIG_$sym=y" .config || { echo "missing CONFIG_$sym"; exit 1; }
done
if grep -Eq '^CONFIG_(USE_APK|TARGET_x86|TESTING_KERNEL|PACKAGE_luci-app-ssr-plus|TARGET_ROOTFS_EXT4FS)=y' .config; then exit 1; fi
version=$(cd "$base" && python3 -B scripts/ci.py kernel)
checksum=$(awk -v src="archives/linux-$version.tar.xz" '$2 == src {print $1}' ../SOURCES.sha256)
sha256sum -c <<< "$checksum  dl/linux-$version.tar.xz"
for stage in tools/install toolchain/install target/linux/prepare target/linux/compile world; do
  status "building $stage"
  if [[ $stage == world ]]; then
    make -j"${JOBS:-10}" package/system/usign/host/compile
    (cd "$base" && bash upgrade/install.sh "${TB_KEY_ACTION:-}")
  fi
  make -j"${JOBS:-10}" "$stage" || { status "retry $stage serial"; make -j1 "$stage" V=s; }
done
stage=pack
status 'checking images'
cd "$base"
bash pack.sh
if [[ ${TB_KEY_ACTION:-} == public-only ]]; then
  status 'UNSIGNED: signing-request prepared; offline approval and signature required'
else
  status 'DONE: images checked, hardware not tested'
fi
