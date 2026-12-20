#!/usr/bin/env bash
# Only produce regular files; never write a disk or alter the original images.
set -euo pipefail
umask 022
src=${1:?Usage: bash pack-16g.sh BOARD_PROJECT NEW_OUTPUT_DIRECTORY}
dst=${2:?Specify an unused output directory}
out=$src/out/openwrt
u=$src/.work/openwrt/staging_dir/host/bin/unsquashfs4
[[ ! -e $dst && ! -L $dst ]] || { echo "Output exists: $dst" >&2; exit 1; }
[[ $(stat -c %s "$out/boot_linux.img") == 67108864 && $(stat -c %s "$out/rootfs.img") == 134217728 ]]
stage=$(mktemp -d -- "${dst}.tmp.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
"$u" -lln "$out/rootfs.img" > "$stage/rootfs-permissions.txt"
for dir in bin sbin lib usr/lib; do
  awk -v n="squashfs-root/$dir" '$1=="drwxr-xr-x" && $NF==n {ok=1} END{exit !ok}' "$stage/rootfs-permissions.txt" || { echo "Bad directory mode: /$dir" >&2; exit 1; }
done
for f in etc/passwd sbin/ubusd; do
  awk -v n="squashfs-root/$f" '$1 ~ /^-r..r..r/ && $NF==n {ok=1} END{exit !ok}' "$stage/rootfs-permissions.txt" || { echo "Not world readable: /$f" >&2; exit 1; }
done
awk '$NF=="squashfs-root/sbin/ubusd" && substr($1,10,1)=="x" {ok=1} END{exit !ok}' "$stage/rootfs-permissions.txt"
boot=$stage/boot_linux-32MiB.img
cp -- "$out/boot_linux.img" "$boot"
resize2fs "$boot" 32M
e2fsck -fn "$boot"
[[ $(stat -c %s "$boot") == 33554432 ]]
mkdir "$stage/boot-check"
for f in boot.scr openwrt.itb boot.cmd SHA256SUMS; do
  debugfs -R "dump /$f $stage/boot-check/$f" "$boot" >/dev/null 2>&1
  [[ -s $stage/boot-check/$f ]]
done
(cd "$stage/boot-check" && sha256sum -c SHA256SUMS)
rm -r -- "$stage/boot-check"
cp -- "$out/rootfs.img" "$stage/rootfs.img"
(cd "$stage" && sha256sum boot_linux-32MiB.img rootfs.img > SHA256SUMS && sha256sum -c SHA256SUMS)
mv -T -- "$stage" "$dst"
trap - EXIT
echo "16 GB board images: $dst (do not flash out/openwrt/openwrt.img)"
