#!/usr/bin/env python3
"""Port the pinned Toybrick board inputs to a separate Lean 6.18.y snapshot."""
from scripts.ci import kernel_version
from pathlib import Path
import difflib
import re
import shutil
import subprocess

root = Path.cwd()
source = root / 'inputs'
lean = root / 'lede'
rk = lean / 'target/linux/rockchip'
kpatch = rk / 'patches-6.18'
probe = root / 'probe'
assert 'KERNEL_PATCHVER:=6.18\n' in (rk/'Makefile').read_text()
version = kernel_version(root)
assert f'LINUX_VERSION-6.18 = .{version.split(".")[-1]}' in (lean/'include/kernel-6.18').read_text().splitlines()
assert (probe/'drivers/usb/dwc3/core.c').is_file()
patch = next((source/'patches/openwrt').glob('0001-*.patch')).read_text()

def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or path.read_text() != text:
        path.write_text(text)

def install(src, dst, mode=0o644):
    write(dst, src.read_text())
    dst.chmod(mode)

def added(text):
    return '\n'.join(x[1:] for x in text.splitlines() if x.startswith('+') and not x.startswith('+++'))+'\n'

# Generate context-correct unified diffs against the exact upstream kernel. No fuzzy matches.
def refresh(src):
    original = src.read_text()
    header = original.split('\n---\n', 1)[0].replace('Linux 6.12', 'Linux 6.18')
    if '\n--- a/' in header:
        header = header.split('\n--- a/',1)[0]
    result = header+'\n---\n'
    parts = re.split(r'^--- a/([^\n]+)\n\+\+\+ b/[^\n]+\n',original,flags=re.M)
    assert len(parts)>1
    for name, section in zip(parts[1::2],parts[2::2]):
        before=(probe/name).read_text(); after=before
        chunks=re.split(r'^(@@ [^\n]+)\n',section,flags=re.M)
        for hunk,chunk in zip(chunks[1::2],chunks[2::2]):
            lines=chunk.splitlines(keepends=True)
            old=''.join(l[1:] for l in lines if l[0] in ' -')
            new=''.join(l[1:] for l in lines if l[0] in ' +')
            if name=='drivers/usb/dwc3/core.c':
                # Keep the new tracepoint; role cleanup is now in dwc3_core_remove().
                old=old.replace('dwc->current_dr_role = mode;','dwc->current_dr_role = mode;\n\ttrace_dwc3_set_prtcap(mode);').replace('&pdev->dev','dwc->dev')
                new=new.replace('dwc->current_dr_role = mode;','dwc->current_dr_role = mode;\n\ttrace_dwc3_set_prtcap(mode);').replace('&pdev->dev','dwc->dev')
            if 'dwc3_resume_common(' in hunk:
                start=after.index('static int dwc3_resume_common(')
                end=after.index('\n}',start)
                assert after[start:end].count(old)==1
                after=after[:start]+after[start:end].replace(old,new,1)+after[end:]
                continue
            if after.count(old)!=1:
                raise ValueError((src.name,name,after.count(old),old[:150]))
            after=after.replace(old,new,1)
        result+=''.join(difflib.unified_diff(before.splitlines(True),after.splitlines(True),'a/'+name,'b/'+name))
    write(kpatch/src.name,result)

for src in sorted((source/'patches/kernel').glob('*.patch')):
    if src.name.startswith('145-'):
        refresh(src)
    else:
        install(src,kpatch/src.name)
    subprocess.run(['patch','-s','--batch','--dry-run','-F0','-p1','-i',str(kpatch/src.name)],cwd=probe,check=True)
    print('checked',src.name)
for src in (source/'dts').glob('*.dts*'):
    install(src, rk/'files-6.18/arch/arm64/boot/dts/rockchip'/src.name)
for src in (source/'rootfs').rglob('*'):
    if src.is_file():
        install(src,rk/'armv8/base-files'/src.relative_to(source/'rootfs'),0o755)
for section in patch.split('diff --git ')[1:]:
    if '/140-arm64-dts-' in section[:140]:
        write(kpatch/Path(section.split()[0]).name,added(section))
    if '/base-files/etc/inittab ' in section[:140]:
        write(rk/'armv8/base-files/etc/inittab',added(section))
# Keep Lean's own SoC symbols. Bring over only the board-specific config changes.
config=rk/'armv8/config-6.18'
symbol=lambda s:s.removeprefix('# ').split('=')[0].split()[0]
overrides=added(patch.split('diff --git ')[1]).splitlines()
values={symbol(l):l for l in overrides}
assert 'CONFIG_ARM_RK3399_DMC_DEVFREQ_ROUND_PROBE_ONLY' in values
lines=[l for l in config.read_text().splitlines() if l and symbol(l) not in values]
write(config,'\n'.join(sorted(lines+list(values.values()),key=symbol))+'\n')
# Lean has no Device/rk3399 helper. Do not inherit a generic SD/GPT/sysupgrade pipeline.
arm=rk/'image/armv8.mk'
profile=added(patch.split('diff --git ')[3]).split('  DEVICE_PACKAGES :=')[0]
assert 'define Device/toybrick_tb-rk3399prod' in profile
profile=profile.replace('  $(Device/rk3399)','  SOC := rk3399')
profile+='''  DEVICE_PACKAGES := block-mount e2fsprogs kmod-fs-ext4 kmod-loop kmod-usb-hid \\
\tkmod-tun kmod-inet-diag kmod-nft-tproxy kmod-r8169 ip-full ethtool \\
\tfdisk lsblk blkid mmc-utils openssh-sftp-server tcpdump-mini ca-bundle
endef
TARGET_DEVICES += toybrick_tb-rk3399prod
'''
marker='\n# Toybrick TB-RK3399ProD: existing vendor GPT\n'
write(arm,arm.read_text().split(marker)[0].rstrip()+'\n'+marker+profile)
# The mirror hash in this LEDE snapshot corresponds to a .tar.zst archive.
# Override only the archive extension, not the source revision or checksum.
fortify = lean / 'toolchain/fortify-headers/Makefile'
recipe = fortify.read_text()
anchor = 'PKG_SOURCE_URL:=https://github.com/jvoisin/$(PKG_NAME).git\n'
archive = 'PKG_SOURCE:=$(PKG_NAME)-$(PKG_VERSION).tar.zst\n'
if archive not in recipe:
    if recipe.count(anchor) != 1 or 'PKG_SOURCE:=' in recipe:
        raise ValueError('Unexpected fortify-headers recipe; check the LEDE revision')
    write(fortify, recipe.replace(anchor, anchor + archive))
