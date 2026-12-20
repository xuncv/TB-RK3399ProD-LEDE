# TB-RK3399ProD 16GB：用 RKDevTool 更新已适配的板子

**先判断能不能用这篇教程。** 这里记录的是一块 2 GB + 1 GB + 16 GB 板从已适配的 OpenWrt 转到 Lean 6.18.66 的过程。截图来自该次操作，不是对每个 Actions 构建的实机背书。图中本地路径已遮盖。

| 设备现在是什么状态？ | 下一步 |
| --- | --- |
| 已经可以从 p15 进入 Linux、p16 挂载根文件系统，GPT 和启动链均匹配 | 继续核对以下各项。普通更新只写 p15 和 p16。 |
| 原厂 Android、新板、启动链不明 | **停。** 实验板首次改装时另行适配了配套 U-Boot 与 trust。仓库没有这些文件，下载包不能完成这一步。 |
| 仅有 MASKROM、分区表不同、换过 eMMC、32GB 板 | **停。** 见[恢复边界](TROUBLESHOOTING.md#恢复边界)。 |
| 想从 LuCI 上传文件或保留原配置 | 先看[签名与升级限制](SAFETY.md)。不要把下面的 USB 镜像交给 LuCI。 |

## 1. 先准备回退，再下载镜像

1. 备份当前配置、额外安装的程序、证书等到板外，并保存一对已在本机启动过的正常镜像和对应校验表。USB 重写 rootfs **按配置会丢失处理**。先确认能进 LOADER，有独立管理路径和救援材料。
2. 本板如承担 DNS 或网关职责，先安排备用服务和维护窗口，断开生产 LAN。首次启动可能发 DHCP 和 IPv6 RA。不要靠正在刷写的设备维持远程连接。
3. 登录 GitHub，在 [Actions](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/workflows/build.yml) 打开**包含成功上传步骤**的运行，下载 `toybrick-16gb-…-test-…`。先核对下载页显示的 ZIP SHA256（若提供），再解压到独立目录。不要混用两次构建或旧模板中的同名文件。先读包内 `SAFETY.md`。
4. 在解压目录运行下列 PowerShell 脚本，验证两个文件的字节数及 SHA256。也可在 Linux 下执行 `sha256sum -c SHA256SUMS` 校验全包。包内校验表不能独自证明下载来源可信。

```powershell
$ErrorActionPreference = 'Stop'
$sums = Get-Content -LiteralPath .\SHA256SUMS
$expected = @{'boot_linux-32MiB.img'=33554432; 'rootfs.img'=134217728}
foreach ($name in $expected.Keys) {
    $f = Get-Item -LiteralPath $name
    $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($f.Length -ne $expected[$name] -or $sums -cnotcontains "$hash  $name") {
        throw "STOP: $name"
    }
    Write-Host "OK $name $hash"
}
```

**任何不一致都不要写盘。** `-sysupgrade.bin` 不是 USB 镜像。Actions 使用一次性密钥，USB 安装测试镜像也会更换设备信任的公钥；下次 CI 构建无法接续在线升级。

## 2. 连接 OTG 并进入 LOADER

本次环境：Windows、Rockusb 驱动 5.13.0.0、RKDevTool v2.82。这里只记录已用过的版本，不附带驱动或刷写工具。

1. 板子正常关机后断开 DC。用支持数据传输的 USB-A 转 Type-C 线接电脑与本板 **HDMI 下方的 Type-C OTG 口**，不是两个 USB-A 主机口。只接一块待刷板。不同硬件修订先确认丝印。
2. 按住 **REC**，接通原配 DC 电源，约 3–5 秒后松开。打开「下载镜像」页，确认底部显示 **发现一个 LOADER 设备**。若找不到、识别到多个设备或只显示 MASKROM，先停止。
3. 不点「执行」。先清除旧勾选，点「设备分区表」，核对右侧 GPT。若已有可运行的 Linux，可在关机前按[只读检查](TROUBLESHOOTING.md#核对物理容量)记录设备容量。不要把备份 GPT 头的地址当作物理盘末尾。

## 3. 对照 GPT，创建两个全新下载项

以下地址是 **512 字节单位的十六进制 LBA**，不是字节偏移或内存地址。先按[完整安全表](SAFETY.md)核对物理容量、标签、分区起点与长度。

| 目标 GPT 分区 | 下载地址 | 本次构建的文件 | 文件大小 |
| --- | --- | --- | ---: |
| p15 `boot_linux` | `0x00BF0000` | `boot_linux-32MiB.img` | 32 MiB |
| p16 `rootfs` | `0x00C00000` | `rootfs.img` | 128 MiB |

**先看右侧蓝框的 GPT，而不是左边行号。** 下图是首次尝试前的历史截图，红框里的地址正确，但当时第 11 行复用了 Backup 模板，随后写入失败。**不要照抄这两行的来源。**

![历史截图：右边 p15 和 p16 是 GPT 编号，左边 10、11 是工具行号，下方显示一个 LOADER](images/loader-gpt.png)

- 在「下载镜像」表格上右键 **添加项**，为两张镜像分别建空白项，填入上表的地址与完整文件路径。尤其不要把旧 `Backup` 行改名当 rootfs。复核路径末尾被截断的文件名。
- 只勾选新建的两项。不要勾选 Loader、Parameter、Uboot、trust、Misc、Boot、Recovery 或 Backup。不要擦除整盘、重分区，或使用「升级固件」页。
- 本板 p3 `0x6000` 是 `misc`，不是社区示例的启动分区。p4 `boot` 虽然也是 32 MiB，但不是 Linux 启动分区。p15 与 p16 起点仅差 32 MiB，64 MiB 启动镜像会覆盖后一个分区。不要用 224 MiB 组合镜像，也不要截断大镜像来凑尺寸。

## 4. 执行并检查日志

确认两个地址、文件、勾选状态、供电和救援条件后才点「执行」。保持 USB 和 DC 稳定。要看两份文件各自的下载记录及最后的「下载完成」。单项 100% 只说明那一项进度结束。出现错误先保存日志，不要在部分写完时强制重启。

### 实例：boot 已写完，rootfs 报分区过小

![首次尝试：boot 到达 100%，随后 rootfs 下载失败](images/backup-error.png)

```text
ERROR:DownloadImage-->image size is larger than partition,image=262144,partition=229376
```

这里的两个数分别是 128 MiB 与 112 MiB（每扇区 512 字节）。右侧 GPT 的 p16 实际有 17,952,735 个扇区。**112 MiB 是本次旧模板行的限制，不是 p16 的真实容量。** 若你实际的 GPT 不匹配，不能按此案例处理。

本次已确认 p15 完成、p16 尚未开始写、板子仍在 LOADER，且两份镜像来自同一构建。取消原行勾选，右键「添加项」新建 rootfs 行，核对 `0x00C00000` 和原文件，只补写这一项。下图第 12 行是新行，第 11 行 Backup 已取消勾选。**仅写一项是这次中断后的恢复，不是常规流程。**

![补写成功：新建 rootfs 项，旧 Backup 和 boot_linux 均未勾选，日志为下载完成](images/rootfs-retry.png)

若不能确定哪一项成功、出现校验失败、断电或设备模式改变，请停止并保留现场，不猜测续写位置。不要为绕过报错修改 GPT 或缩小 rootfs。

## 5. 首次启动验收

确认本轮写入完成后，用正常复位流程退出下载模式，松开 REC。工具不再发现 LOADER 不代表失败。先让板子在隔离环境启动，首次创建 overlay 时不要频繁断电。用串口或直连网卡核对管理地址；电脑的直连网卡不需要默认网关。先核验新 SSH 主机指纹，再登录。

```sh
ubus call system board
ubus call network.interface.lan status
ip -br addr
mount | grep -E ' /rom | /overlay | on / '
df -h /overlay
ps | grep -E '[u]busd|[n]etifd|[d]nsmasq|[u]httpd'
logread | tail -n 40
```

应看到正确的板型和内核、只读 SquashFS `/rom`、可写 ext4 `/overlay`、SSH 和 LuCI。原型可用 overlay 约 7.9 GiB，不是 128 MiB。隔离验证正常重启、冷启动和配置持久化，再考虑接回网络。

如果用作旁路由，先设置管理员密码、无冲突的地址、正确网关及 DNS，确认不会对生产网提供 DHCPv4、DHCPv6、RA 或 NDP 代理。保留 DNS 解析与关闭 DHCP 分配可以同时实现。先测试一个终端的双栈解析、网关和出口，再恢复其他业务。安装了插件不等于透明分流已经可用。

下一步：[启动排障和回退](TROUBLESHOOTING.md) · [签名与在线预检](SAFETY.md) · [构建说明](BUILD.md)
