# Toybrick TB-RK3399ProD 16GB · Lean LEDE

[![GitHub Actions](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/workflows/build.yml/badge.svg)](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/workflows/build.yml)

这是独立的板级移植工程，不是 LEDE 源码镜像。它把固定版本的 Toybrick 板级输入适配到 `coolsnowwolf/lede` 的 `rockchip/armv8`，生成带有中文 LuCI、PassWall2 和 sing-box 的 Linux 6.18.y 固件。没有预置用户网络、分流策略、节点或签名密钥。

**开发预览，暂不提供可直接刷写的发行版。** 只针对已具备兼容启动链、且分区布局完全匹配的 16GB 板。不是原厂系统的一键转换工具。请先阅读 [设备与升级限制](docs/SAFETY.md) 和 [上游来源及许可说明](NOTICE.md)。

## 下载和刷机

[查看成功构建并下载](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/workflows/build.yml?query=is%3Asuccess) · [Windows 刷机图解](docs/FLASH.md) · [启动排障与救援](docs/TROUBLESHOOTING.md) · [长期签名](docs/SIGNING.md)

登录 GitHub，打开含 **Upload test images** 成功步骤的运行，在 **Summary → Artifacts** 下载 `toybrick-16gb-…-test-…`。每日检查可能只检查更新，不生成文件。测试包保留 7 天；过期可手动重建，但 Latest 可能已经变化，签名密钥也会变化。

| 我想做什么 | 应使用什么 |
| --- | --- |
| 给已适配、布局匹配的 16GB 板做 USB 更新 | 同一包内的 `boot_linux-32MiB.img` 和 `rootfs.img`，先看[图解](docs/FLASH.md) |
| 检查板子为何卡在 ubus、无法挂载或拒绝预检 | [排障手册](docs/TROUBLESHOOTING.md)，不要先擦盘 |
| 长期维护同一台设备 | 在可信环境用原密钥体系自行构建。CI 的 `-sysupgrade.bin` 只用于同批次的隔离测试 |
| 原厂 Android 首次改装、32GB 或启动链不明 | 不适用；仓库不含转换所需的厂商启动链 |

## 从哪里开始

不下载源码、不生成密钥的检查：

```bash
make check
make sources
```

完整的 Linux 构建步骤、如何复用已有归档和如何保管升级签名密钥见 [构建说明](docs/BUILD.md)。

在 **Actions → Build TB-RK3399ProD 16GB → Run workflow** 选择 `stable`（固定 6.18.66）或 `latest`（跟随上游 6.18.y）。成功后可在该次运行的 **Artifacts** 下载测试镜像和构建记录，保留 7 天。**临时密钥每次不同，不能用来给现有生产设备升级，也不能在不同运行间直接升级。** 不要强刷。

| 入口 | 用途 |
| --- | --- |
| `SOURCES.sha256`、`scripts/fetch.sh` | 固定 LEDE、四个 feeds 和 Linux 源码归档 |
| `BOARD.sha256`、`scripts/board.py` | 从指定 Git 提交读取 15 个板级文件，不使用本机工作树的改动 |
| `port.py`、`lean.config` | 生成设备定义、内核补丁、DTS、板级 rootfs 并选包 |
| `pack.sh`、`scripts/pack-16g.sh` | 检查 FIT、设备树、文件权限并生成分区镜像 |
| `upgrade/` | 板型校验、签名、LuCI 集成和普通文件模拟测试 |

## 验证范围

- 移植原型在一块 16GB 实机上经 USB 写入后正常启动。已观察到 6.18.66 内核、千兆链路、可写 ext4 overlay、SSH 和 LuCI。
- 该原型的首次 `sysupgrade -T` 因整盘容量判断错误而拒绝升级。修正后的布局与签名检查在板上临时验证通过；本仓库保留修正及回归测试。在线写入、重启和配置还原未完成实机验收。
- [6.18.69 构建记录](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/runs/50606395896)：离线构建、19 项升级模拟和测试包上传通过。未完成此版本实机启动和在线升级验收。未验证 32GB、无线、蓝牙或 NPU。

## 许可

本项目原创部分使用 [GPL-2.0-or-later](LICENSE)。上游输入保留各自许可，详见 [NOTICE.md](NOTICE.md)。
