#!/usr/bin/env python3
"""Run the shipped ash updater with synthetic sysfs and regular files, never hardware."""
from pathlib import Path
import gzip, hashlib, io, os, shutil, subprocess, sys, tarfile, tempfile

base=Path.cwd()
out=Path(sys.argv[1]).resolve()
if not __debug__ or os.geteuid() == 0 or not (out/'rootfs.img').is_file():
    raise SystemExit('Use a normal user, enabled Python assertions and a checked image directory')
host=base/'lede/staging_dir/host/bin'
board='rockchip,rk3399pro-toybrick-prod'

def put(p,s):
    p.parent.mkdir(parents=True,exist_ok=True)
    p.write_text(s+'\n')

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

with tempfile.TemporaryDirectory(prefix='tb-test-',dir='/tmp') as tmp:
    t=Path(tmp); dev=t/'dev'; dev.mkdir(); image=t/'firmware.bin'
    signed=out/'lean-tb-rk3399prod-16g-sysupgrade.bin'
    shutil.copyfile(signed,image)
    pub=t/'toybrick.pub'; shutil.copyfile(base/'keys/firmware.pub',pub)
    source=(base/'upgrade/platform.sh').read_text()
    for path in ['/sys/class/block','/tmp/sysinfo','/proc/cmdline','/proc/self/mountinfo','/proc/device-tree','/lib/upgrade/toybrick.pub']:
        source=source.replace(path,str(t/path[1:]) if 'toybrick.pub' not in path else str(pub))
    source=source.replace('/dev/${',str(dev)+'/${').replace('[ -b ', '[ -f ')
    assert 'of="/dev/' not in source and '=/dev/' not in source and 'in /sys/class/block/' not in source
    test=t/'platform.sh'; put(test,source)
    put(t/'tmp/sysinfo/board_name',board); put(t/'proc/cmdline','root=PARTLABEL=rootfs rootwait')
    put(t/'proc/device-tree/compatible',board+'\0rockchip,rk3399pro\0')
    layout=t/'sys/class/block'; disk=layout/'mmcblk1'
    for name,value in [('device/type','MMC'),('queue/logical_block_size','512'),('size','30777344'),('ro','0')]: put(disk/name,value)
    for num,name,start,sectors in [(15,'boot_linux',12517376,65536),(16,'rootfs',12582912,17952735)]:
        part=layout/('mmcblk1p'+str(num))
        for f,value in [('partition',str(num)),('uevent','PARTNAME='+name),('start',str(start)),('size',str(sectors)),('ro','0'),('dev','179:'+str(num))]:put(part/f,value)
        put(dev/part.name,'old')
    rom='1 0 179:16 / /rom ro - squashfs /dev/root ro\n2 0 0:20 / / rw - overlay overlay rw'
    ram='3 0 0:21 /root / rw - tmpfs tmpfs rw'
    m=t/'proc/self/mountinfo';put(m,rom)
    boot=dev/'mmcblk1p15';root=dev/'mmcblk1p16'
    # Use BusyBox applets in preference to the host coreutils.
    tools=t/'bin';tools.mkdir()
    for name in 'awk dd sha256sum head wc grep hexdump tr cat mktemp rm gzip'.split():
        (tools/name).symlink_to(shutil.which('busybox'))
    env=dict(os.environ,PATH=f'{tools}:{host}:/usr/bin:/bin')
    def run(label,success,cmd='platform_check_image',backup=''):
        sh='. "$1"; notify_firmware_broken(){ echo NONFORCEABLE >&2; }; '+cmd+' "$2"'
        r=subprocess.run(['busybox','ash','-c',sh,'ash',str(test),str(image)],env=dict(env,UPGRADE_BACKUP=str(backup)),capture_output=True,text=True)
        if (r.returncode==0)!=success or (not success and cmd=='platform_check_image' and 'NONFORCEABLE' not in r.stderr):
            raise RuntimeError((label,r.returncode,r.stdout,r.stderr))
        print('PASS',label,flush=True)
    run('valid signed image, mount and GPT',True)
    put(disk/'size','30535680');run('reject GPT backup LBA + 1 as physical size',False);put(disk/'size','30777344')
    run('reject flashing from mounted root',False,'platform_do_upgrade')
    for p in ['mmcblk1p15/start','mmcblk1p16/uevent','mmcblk1p16/size','mmcblk1/device/type','mmcblk1/size']:
        file=layout/p;old=file.read_bytes();put(file,'invalid');run('reject '+p,False);file.write_bytes(old)
    put(t/'tmp/sysinfo/board_name','wrong');run('reject other board',False);put(t/'tmp/sysinfo/board_name',board)
    # CRC-valid container with a changed payload: only the firmware signature can reject it.
    meta=t/'meta';fw=host/'fwtool';subprocess.run([fw,'-i',meta,'-t',image],check=True)
    with image.open('r+b') as f:
        f.seek(4096);old=f.read(1);f.seek(4096);f.write(bytes([old[0]^1]))
    subprocess.run([fw,'-I',meta,image],check=True);subprocess.run([fw,'-i',t/'recheck',image],check=True)
    run('reject changed payload with regenerated fwtool CRC',False)
    with image.open('r+b') as f:f.truncate(33751040)
    run('reject truncated input',False)
    assert boot.read_text()==root.read_text()=='old\n'
    shutil.copyfile(signed,image)
    put(m,ram+'\n4 0 7:0 / /overlay rw - ext4 /dev/loop0 rw')
    run('reject still-mounted overlay',False,'platform_do_upgrade')
    put(m,ram);archive=t/'sysupgrade.tgz';put(archive,'not-gzip')
    run('reject bad backup before writes',False,'platform_do_upgrade',archive)
    assert boot.read_text()==root.read_text()=='old\n'
    with archive.open('wb') as f:f.truncate(7340033)
    run('reject oversized backup',False,'platform_do_upgrade',archive)
    assert boot.read_text()==root.read_text()=='old\n'
    # Inject faults only in the temporary copy, never the packaged script.
    marker='dd if="$src" of="$dev"'
    assert source.count(marker)==1
    put(test,source.replace(marker,'return 1 # '+marker))
    run('stop on rootfs write error',False,'platform_do_upgrade')
    assert boot.read_text()==root.read_text()=='old\n'
    put(test,source.replace('got=$(dd if="$dev"','printf BAD >"$dev"; got=$(dd if="$dev"'))
    run('readback mismatch prevents boot write',False,'platform_do_upgrade')
    assert boot.read_text()=='old\n' and root.read_bytes()==b'BAD'
    put(test,source)
    run('RAM stage, no backup',True,'platform_do_upgrade')
    assert digest(root)==digest(out/'rootfs.img') and digest(boot)==digest(out/'boot_linux-32MiB.img')
    stream=io.BytesIO()
    with tarfile.open(fileobj=stream,mode='w') as tar:
        info=tarfile.TarInfo('etc/config/example');info.size=4;tar.addfile(info,io.BytesIO(b'test'))
    archive.write_bytes(gzip.compress(stream.getvalue(),mtime=0))
    run('RAM stage, keep settings',True,'platform_do_upgrade',archive)
    raw=bytearray((out/'rootfs.img').read_bytes());pos=(int.from_bytes(raw[40:48],'little')+65535)&~65535
    raw[pos:pos+archive.stat().st_size]=archive.read_bytes()
    assert root.read_bytes()==raw and digest(boot)==digest(out/'boot_linux-32MiB.img')
    assert gzip.decompress(raw[pos:pos+archive.stat().st_size])==stream.getvalue()
    print('PASS backup at 64 KiB aligned offset',pos,'and both complete image comparisons')
