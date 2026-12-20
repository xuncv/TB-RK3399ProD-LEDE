# 来源与许可边界

本仓库的原创移植代码、构建脚本、测试及文档采用 [GNU General Public License v2.0](LICENSE) 或其后续版本（`GPL-2.0-or-later`）。此声明仅适用于本项目有权许可的部分，不重新授权任何第三方代码。仓库不含预编译固件。

## 板级参考

感谢 [spance/tb-rk3399prod-openwrt](https://github.com/spance/tb-rk3399prod-openwrt/tree/7d9c7613463da5433530d22308f518fe86fd26e0)。本项目参考其设备定义、内核补丁、启动镜像及网络配置，将 6.12 适配移植至 Lean 6.18，并针对实测 16GB 布局单独打包。

`BOARD.sha256` 仅列路径和校验值。构建时从上游固定提交获取文件，不在本仓库复制上游仓库、归档或历史。该提交的 DTS 和 DTSI 声明 `(GPL-2.0+ OR MIT)`。该提交未发现覆盖整个仓库的统一许可文件，不能把设备树的声明套用到其余脚本、补丁和文档。外部获取也不能替代对使用、修改及再分发权限的确认。

## 其他依赖

- [Lean LEDE](https://github.com/coolsnowwolf/lede)、[LuCI](https://github.com/coolsnowwolf/luci)、[packages](https://github.com/coolsnowwolf/packages)、[routing](https://github.com/coolsnowwolf/routing)、[helloworld](https://github.com/fw876/helloworld)：固定提交写入 `SOURCES.sha256` 的归档名。
- [Linux](https://www.kernel.org/) 6.18.y 及其补丁、LuCI 变更、第三方软件包按各自适用的许可证处理。修改脚本中涉及上游代码的部分也需要复核。
- 刷机手册中的工具截图为历史操作记录的裁剪、脱敏和标注，工具界面与标识归原权利人所有，不属于本项目的重新授权范围。
- 不提供 Rockchip Loader、U-Boot、trust 或厂商工具。分发二进制前须核对各项许可证、版权声明及对应源码、构建材料的提供义务。

## 二进制分发复核（未通过）

[6.18.69 测试构建](https://github.com/xuncv/TB-RK3399ProD-LEDE/actions/runs/50606395896) 的 `packages.manifest` 包含 `sing-box 1.14.10-1`（[配方声明 GPL-3.0-or-later](https://github.com/coolsnowwolf/packages/blob/aee39188ccfcf997dba0fd46b66fda0186f139aa/net/sing-box/Makefile)）以及 `r8169-firmware 20260910-2`（[打包规则](https://github.com/coolsnowwolf/lede/blob/b42f68093931a7e8925225419ae2920f5fcd2ccd/package/firmware/linux-firmware/realtek.mk)）。还需逐个核对固件文件的再分发条款及通知、板级文件授权、完整依赖清单和对应源码交付。版本与哈希清单不是完整对应源码。公开 Artifact 也可能构成分发，不能因为是测试版或保存期短就免除义务。未完成复核前不要转发镜像或创建正式 Release。

## 发布前检查

1. 纳入其他源码或发布固件前，逐项核实第三方文件的来源、署名、适用许可及对应源码义务；未确认可再分发的内容不要打包。
2. 检查 `git diff --cached` 和 `python3 -B scripts/check.py --index`。不要使用 `git add -f` 纳入构建产物。自动检查只能发现部分常见误提交。
3. 从干净检出构建并复测，按硬件区分验证状态。源码归档只从审核过的 Git 树生成，禁止压缩整个构建目录。
