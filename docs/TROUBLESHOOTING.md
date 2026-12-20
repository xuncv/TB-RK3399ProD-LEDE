# TB-RK3399ProD 16GB：启动排障与恢复

先保存完整日志。**不要先改 GPT、格式化 overlay 或重刷 Loader。** 本文区分历史故障和建议检查，不把每次黑屏都归结为同一个原因。USB 操作、工具截图和 `Backup` 容量误判见[刷机手册](FLASH.md)。

## 核对物理容量

在已启动的 Linux 中只读检查。不要假设 eMMC 永远是 `mmcblk0` 或 `mmcblk1`。本板应只有一个类型为 MMC 的候选盘。

```sh
for d in /sys/class/block/mmcblk[0-9]*; do
    [ -r "$d/device/type" ] && [ "$(cat "$d/device/type")" = MMC ] || continue
    case "${d##*/}" in mmcblk[0-9]|mmcblk[0-9][0-9]) ;; *) continue ;; esac
    echo "${d##*/} sectors=$(cat "$d/size") logical=$(cat "$d/queue/logical_block_size")"
    for n in 15 16; do
        p=${d}p$n
        [ -r "$p/start" ] || { echo "missing p$n"; continue; }
        echo "p$n start=$(cat "$p/start") sectors=$(cat "$p/size")"
        grep '^PARTNAME=' "$p/uevent"
    done
done
cat /proc/cmdline
```

| 实测项 | 值（十进制） |
| --- | --- |
| 逻辑扇区、整盘扇区数 | 512 字节、30,777,344 |
| p15 `boot_linux` | 起点 12,517,376，长度 65,536 |
| p16 `rootfs` | 起点 12,582,912，长度 17,952,735 |

早期 Lean 原型误用了 GPT 备份头 LBA 加一，即 30,535,680。实际主 GPT 头和分区数组的 CRC32 均正确，但备份头并不在物理末尾。错误容量检查会让 `sysupgrade -T` 返回 `Not the expected TB 16GB eMMC layout or mount state`。**不能为使预检通过而移动 GPT 备份头或强刷。** 当前源码已修正；新包内的修正不会自动改变运行中的旧校验器。相同提示还可能是板型、启动参数、只读状态或挂载不符。

## 根据启动阶段定位

| 观察到的最后现象 | 先检查 |
| --- | --- |
| 未发现 LOADER | 数据线、OTG 接口、REC 时序、Rockusb 驱动和 DC 供电。只有 MASKROM 时停止普通流程。 |
| HDMI 黑屏、串口乱码 | 核对引脚和逻辑电平、共地、交叉 TX/RX。实测 UART2 为 `1500000 8N1`，勿接 RS-232 电平。黑屏不代表 U-Boot 没运行。 |
| BL31、OP-TEE 或 trust 错误 | 保存上电开始的串口日志，核对启动链是否原先已验证的配套版本。不要混用其他板的二进制。 |
| 找不到 `boot.scr`、`openwrt.itb` | 核对实际 MMC 编号、p15 和 ext2 启动文件。`0x10000000` 是 RAM 加载地址，不能填到下载器里。 |
| 等待根设备或 VFS 挂载失败 | 核对 p16 标签及 `root=PARTLABEL=rootfs rootwait rootfstype=squashfs`；不要硬编码其他机器的 MMC 号。 |
| 停在 `procd: - ubus -` | 先看下方权限案例，确认 `ubusd` 能否以非 root 权限运行。 |
| 可以登录但配置重启后消失 | 检查是否处于 failsafe 或 initramfs、`fstools_overlay_fstype=ext4`、`/rom` 和 `/overlay` 的挂载及内核日志。 |
| 有串口但 LuCI 不通 | 核对物理链路、实际地址、电脑路由和 Wi-Fi 地址冲突，再查 `ubus`、`netifd`、`rpcd`、`uhttpd`。 |

## 实例：系统在 ubus 附近卡住

![早期 OpenWrt 诊断现场：已切换 ext4 overlay，procd 显示 ubus 后仅见显示驱动日志](images/ubus.jpg)

这是早期 OpenWrt 6.12.94 原型的故障，不是 6.18.69 的实机日志。内核已加载并挂载了根文件系统。进入匹配的救援环境后发现 `/bin`、`/sbin`、`/usr/lib` 等目录是 `0750`。非特权用户执行 `/sbin/ubusd` 返回 `Permission denied`，因为没有穿越父目录的权限。

下列命令只查看当前环境。独立 initramfs 的 `/` 位于内存中，不等于 eMMC 的根文件系统。没有挂载目标时，请在编译机上检查实际镜像。

```sh
id
mount
ls -ld / /bin /sbin /lib /usr /usr/lib
ls -l /sbin/ubusd /etc/passwd
ps | grep '[u]busd'
dmesg | grep -Ei 'squashfs|overlay|ext4|mmc'
```

编译机上的只读检查（在解包目录，需要 `squashfs-tools`、`e2fsprogs`）：

```bash
sha256sum -c SHA256SUMS
e2fsck -fn boot_linux-32MiB.img
debugfs -R 'ls -l /' boot_linux-32MiB.img
unsquashfs -lln rootfs.img | grep -E ' squashfs-root/(bin|sbin|lib|usr/lib|sbin/ubusd|etc/passwd)$'
```

启动分区应有 `boot.cmd`、`boot.scr`、`openwrt.itb` 和 `SHA256SUMS`。系统关键目录应允许普通用户遍历（本次修复为 `0755`）。本次从解压前设置 `umask 022`，用普通用户在全新目录重建并刷回配套正常镜像后恢复。只在编译中途修改 umask 不会修复已有目录。不要递归 `chmod 777`，也不要让 `ubusd` 永久以 root 运行。

## 恢复边界

- **GPT、启动链与 LOADER 均正常**：备份现有数据，核对已在这块板启动过的回退镜像对和 SHA256，再按[两分区更新流程](FLASH.md)恢复。恢复基础系统不会恢复原 overlay。跨版本迁移只选择必要配置，不要整包覆盖新系统的账号、主机密钥和系统脚本。
- **在线写入中断**：本机无 A/B 自动回滚。写入后报错不能保证旧内容还在。先保留串口和工具日志，确认设备状态，再决定能否按上一项恢复。
- **只有 MASKROM、GPT 不匹配、启动链未知、缺少回退材料**：停止写入，按具体硬件修订获取已验证的厂商恢复材料。不能把救援 FIT 写入 32 MiB 的 p15，也不能把强制 failsafe 启动镜像留作正常系统。
- **备份不完整**：实验板曾显示 `ReadLBA: Disable`。主 GPT 的 34 个扇区和 eMMC 前 32 MiB 只覆盖部分区域，均不是出厂全盘备份，不能恢复所有系统和用户数据。不要盲目整段回写。
