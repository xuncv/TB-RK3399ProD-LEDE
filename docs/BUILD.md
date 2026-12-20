# 构建 TB-RK3399ProD 16GB 固件

仅支持 **Linux x86_64 普通用户**、区分大小写的本地文件系统、无空白字符的路径。建议预留至少 50 GiB。在新工作区开始前设置 `umask 022`；已有错误权限的构建缓存不能靠中途改 umask 修复。

## 准备环境

在 Debian 上安装 Lean 的标准源码构建依赖，并确认有 Bash、GNU Make、Python 3.10+、Git、curl、GNU tar、xz、zstd、patch、flock、sha256sum、device-tree-compiler、e2fsprogs 和 BusyBox（含 ash）。安装系统依赖后用普通用户执行下列命令。

```bash
umask 022
make check
make sources
make prepare
```

`make sources` 只打印归档名和 URL。`make prepare` 下载缺少的 6 个归档，按 `SOURCES.sha256` 核对后解包；另从固定 Git 提交读取 `BOARD.sha256` 列出的内容。然后转换内核补丁、生成设备定义、安装本地 feeds 并执行 `make defconfig`。不会覆盖已存在的 `inputs/`、`lede/`、`probe/` 或 `feed-src/`。

### 网络受限时

默认从 GitHub 和 kernel.org 获取源码。若内核下载很慢，可以在执行 `make prepare` 前设置公开 HTTPS 镜像根目录。示例：

```bash
export TB_KERNEL_BASE=https://mirrors.tuna.tsinghua.edu.cn/kernel
make sources
```

脚本会在镜像根目录后拼接 `v6.x/` 和文件名，仍按同一个 SHA256 校验。不要把代理、凭据或本机网络参数写进项目文件。如果需要代理，只在当前终端设置 `https_proxy` 等环境变量。`no_proxy` 可让指定的镜像走直连。

### 已有上游仓库和缓存

可用环境变量 `TB_BOARD_REPO` 指定本地上游 Git 仓库。只需包含指定提交，不要求检出该提交。要复用现有缓存，按 `SOURCES.sha256` 的文件名存入 `archives/`。以下命令是 `make prepare` 的替代路径，不要在已准备的工作区重复执行：

```bash
export TB_BOARD_REPO="$(realpath ../tb-rk3399prod-openwrt)"
python3 scripts/board.py --repo "$TB_BOARD_REPO" --check
bash scripts/fetch.sh check
OFFLINE=1 make prepare
```

`OFFLINE=1` 仅限制初始输入获取，不表示整个工具链和软件包可以离线构建。若上游重新打包导致归档哈希变化，停止并核对提交和内容，不要直接跳过校验。五份 GitHub 归档的公开下载结果已与锁定哈希核对，板级仓库的 15 个文件也已按固定提交验证。

## GitHub Actions 试编译

在仓库 **Actions → Build TB-RK3399ProD 16GB → Run workflow** 选择 `main` 手动执行；Fork 后需先启用 Actions。只使用 GitHub 托管的 Ubuntu 24.04 临时虚拟机，不要改成复用生产机器的自托管 Runner。工作流会按需清理虚拟机预装的部分开发套件，并检查剩余磁盘空间。

工作流只需要 `contents: read`。每次运行独立生成测试密钥，不需要配置 Secrets，不使用共享缓存，不上传固件、日志包或密钥。成功后在 Summary 查看校验值，在日志查看模拟测试；失败时先查看出错步骤和末尾诊断。测试签名不适用于升级已安装的其他固件。

## 编译与签名

只在**全新、独立的签名体系**中初始化密钥：

```bash
TB_KEY_ACTION=init-key JOBS=8 make build
```

首次生成 `keys/firmware.sec` 和 `keys/firmware.pub` 后请安全备份。为已有设备续发时，先恢复原密钥对（目录 0700、私钥 0600），改用 `JOBS=8 make build`。不要重置密钥、把私钥放进 `lede/files/` 或让不可信的构建任务接触正式签名密钥。不同密钥签发的升级包不能互换。

`build.sh` 是一次性流水线，详情见 `logs/build.log`、`logs/config.log` 和 `status`。若已有同名输出目录，请先将其移出工作区。保留输入归档和 `keys/`，不要盲目清空工作区。

## 校验产物

```bash
(cd verified-lean-sysupgrade && sha256sum -c SHA256SUMS)
make test-upgrade
```

模拟测试使用普通文件、合成的 sysfs、宿主 usign/fwtool 与 BusyBox ash，不访问真实块设备。输出文件的用途与限制见 [设备与升级限制](SAFETY.md)。`verified-lean-sysupgrade/` 还包含构建配置和检查信息，不要整目录公开发布。
