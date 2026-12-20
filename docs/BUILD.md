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

- `stable`（默认）使用已提交的 `SOURCES.sha256`，Linux 6.18.66。
- `latest` 获取 Lean、LuCI、packages、routing、helloworld 默认分支的提交，检查 GitHub 归档中的提交标识并首次记录 SHA256。内核版本与预期哈希来自同一 Lean 提交，限 6.18.y；跨系列、补丁或配置不兼容时停止。首次记录散列不代表上游代码已审核。板级提交和 15 项 SHA256 不变。

每天北京时间 02:47 检查上游（GitHub 可能延迟）。定时任务对比 Stable 和当前项目提交近期成功的 Latest 记录，同一组合不重复构建；手动运行可强制重建。清单只在临时工作副本中更新，不改动 `main` 或创建 Release。解析任务用只读权限查询历史，编译任务仅需 `contents: read`，无需额外 Secrets。

离线测试通过后登录 GitHub，在该次运行的 **Summary → Artifacts** 下载测试包（7 天）。解压后先阅读 `SAFETY.md`，执行 `sha256sum -c SHA256SUMS`。`build.json` 记录项目提交、上游和板级提交、内核及运行编号；附实际清单、配置种子和 `packages.manifest`。不上传私钥、原始工作区或日志包。

**每次构建生成并丢弃独立测试密钥。** 不同批次不互信，不能拿测试包给生产设备升级。即便首次经 USB 安装测试镜像，也无法使用下一次运行的密钥签发在线更新。需要长期升级时应自行保管独立的正式密钥并在可信环境签名。

## 编译与签名

**长期维护优先使用[仅公钥构建与离线签名](SIGNING.md)。** 在全新工作区准备 `keys/firmware.pub`，运行 `TB_KEY_ACTION=public-only JOBS=4 make build` 只生成 `signing-request/`；需另行审核、回填签名并运行模拟测试。这一模式与下述本地密钥模式互斥。不要把生产私钥交给日常编译机。

以下是隔离测试或整套环境都受信任时的本地签名模式。只在**全新、独立的签名体系**中初始化密钥：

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
