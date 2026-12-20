#!/bin/bash
# Run from the dedicated project root *after* host tools have been built.
set -euo pipefail
umask 022
[[ $EUID != 0 ]]
grep -Fxq 'CONFIG_TARGET_rockchip_armv8_DEVICE_toybrick_tb-rk3399prod=y' lede/.config
[[ $(grep -cE '^CONFIG_TARGET_.*_DEVICE_.*=y$' lede/.config) == 1 ]]
grep -Fxq 'CONFIG_PACKAGE_usign=y' lede/.config
grep -Fxq 'CONFIG_PACKAGE_fwtool=y' lede/.config
usign=lede/staging_dir/host/bin/usign
pub=lede/files/lib/upgrade/toybrick.pub
if [[ ${1:-} == init-key ]]; then
  [[ ! -e keys && ! -e $pub ]] || { echo 'Refusing to replace existing firmware keys'; exit 1; }
  mkdir -m 700 keys
  (umask 077; "$usign" -G -s keys/firmware.sec -p keys/firmware.pub -c 'Toybrick TB-RK3399ProD 16GB firmware v1')
fi
[[ -f keys/firmware.pub && -s keys/firmware.pub ]] || { echo 'Missing keys/firmware.pub' >&2; exit 1; }
[[ ! -e $pub ]] || cmp keys/firmware.pub "$pub"
fingerprint=$("$usign" -F -p keys/firmware.pub)
[[ -n $fingerprint ]]
if [[ ${1:-} == public-only ]]; then
  [[ ! -e keys/firmware.sec && ! -L keys/firmware.sec ]]
else
  [[ -s keys/firmware.sec ]] || { echo 'Missing signing key; refusing to regenerate it.' >&2; exit 1; }
  secret_fingerprint=$("$usign" -F -s keys/firmware.sec)
  [[ $fingerprint == "$secret_fingerprint" ]]
fi
install -Dm644 keys/firmware.pub "$pub"
install -Dm644 upgrade/platform.sh lede/files/lib/upgrade/platform.sh
# Never try to mount partition 1 (uboot) to recover a config on this board.
install -Dm644 /dev/null lede/files/lib/preinit/79_move_config
printf '%s\n' '# TB16 uses fstools rootdisk backup recovery instead.' >lede/files/lib/preinit/79_move_config
# The upstream page does not disable Continue for non-forceable failures.
python3 - <<'PY'
from pathlib import Path
rel='htdocs/luci-static/resources/view/system/flash.js'
src=Path('feed-src/luci/modules/luci-mod-system')/rel
s=src.read_text()
a='if ((!is_valid || is_too_big || res[2].code != 0) && is_forceable) {'
b='if (!is_valid || is_too_big || res[2].code != 0) {\n\t\t\t\t\tcntbtn.disabled = true;\n\t\t\t\t}\n\n\t\t\t\t'
assert s.count(a)==1
start=s.index(a); end=s.index("body.push(E('div', { 'class': 'right' }",start)
s=s[:start]+b+s[end:]
s=s.replace("cntbtn.disabled = !ev.target.checked;", "cntbtn.disabled = !is_valid || is_too_big || res[2].code != 0;")
s=s.replace("_('Upload a sysupgrade-compatible image here to replace the running firmware.')", "'TB-RK3399ProD 16GB · 仅上传本工程签名的 -sysupgrade.bin，不要上传 USB 分区镜像。请先下载配置备份，保留配置限 7 MiB。'")
dest=Path('lede/files/www')/rel.split('/',1)[1];dest.parent.mkdir(parents=True,exist_ok=True);dest.write_text(s)
PY
