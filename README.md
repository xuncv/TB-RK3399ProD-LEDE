# Toybrick TB-RK3399ProD 16GB · Lean LEDE

[![GitHub Actions](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/workflows/build.yml/badge.svg)](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/workflows/build.yml)

这是独立的板级移植工程，不是 LEDE 源码镜像。它把固定版本的 Toybrick 板级输入适配到 `coolsnowwolf/lede` 的 `rockchip/armv8`，生成带有中文 LuCI、PassWall2 和 sing-box 的 Linux 6.18.y 固件。没有预置用户网络、分流策略、节点或签名密钥。

**开发预览，暂不提供可直接刷写的发行版。** 只针对已具备兼容启动链、且分区布局完全匹配的 16GB 板。不是原厂系统的一键转换工具。请先阅读 [设备与升级限制](docs/SAFETY.md) 和 [上游来源及许可说明](NOTICE.md)。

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
- 独立工程已验证从公开源获取全部输入并生成配置；完整构建与离线检查请以对应提交的 Actions 日志为准。未验证 32GB、无线、蓝牙或 NPU。

## 许可

本项目原创部分使用 [GPL-2.0-or-later](LICENSE)。上游输入保留各自许可，详见 [NOTICE.md](NOTICE.md)。
