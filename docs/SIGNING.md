# 固定升级公钥，离线签名

**适用范围：** 仅限本项目 TB-RK3399ProD 16GB 的实验性 sysupgrade，不是 OPKG 包签名、U-Boot 安全启动或整机安全启动。它不提供防降级或 A/B 回滚。不要将 Actions 临时镜像直接用于生产升级。

升级必须同时满足两点：当前系统信任签发者，而且**新 rootfs 也内置同一把公钥**。只重新签署一个临时 CI 包不能维持跨版本信任。当前设备如果仍使用旧的容量判断逻辑，即使公钥正确也可能拒绝预检，见[容量排查](TROUBLESHOOTING.md#核对物理容量)。

## 1. 先确认信任起点

- 已部署设备：从可信控制台读取 `usign -F -p /lib/upgrade/toybrick.pub`，同时保存公钥文件的 `sha256sum`，与原始离线公钥核对。必须使用原私钥，**不要运行 `init-key`**。没有原私钥时，不存在可无感续签的办法；需要单独安排受控的信任迁移和恢复窗口。
- 新的独立安装：在可信离线机上生成一次专用 usign 密钥。只有新设备第一次安装与该公钥匹配的镜像后，才会信任它。先在隔离设备验证，不要覆盖旧密钥。
- 私钥只留在受控签名机。为它保留两份独立、加密、离线的备份，并在隔离环境演练恢复和验签。不要放进源码、构建目录、Actions Secrets、Artifact、固件、命令行参数内容或公开日志。密钥丢失、疑似泄露或指纹不一致时停止签发。

仅为**全新信任体系**初始化，在离线机的安全目录执行；`mkdir` 失败即停止，不覆盖现有目录：

```bash
set -eu
umask 077
mkdir -m 700 signing-16g
cd signing-16g
usign -G -s firmware.sec -p firmware.pub -c 'Toybrick 16GB firmware'
usign -F -p firmware.pub
sha256sum firmware.pub
```

## 2. 构建机只接收公钥

使用独立、审核过的 Linux 源码目录，[准备工具和固定输入](BUILD.md)。把已核对的公钥放在 `keys/firmware.pub`，没有 `keys/firmware.sec`。不要在有其他密钥的生产构建树试验。

```bash
set -eu
umask 022
make prepare
TB_KEY_ACTION=public-only JOBS=4 make build
(cd signing-request && sha256sum -c SHA256SUMS)
```

此时只有 `signing-request/`，**没有可供在线升级的签名包**。核查输入提交、软件包清单、实际构建日志、补丁、镜像内容和嵌入公钥。独立审核批准两张镜像的 SHA256，并通过可信的第二渠道将批准值交给签名人，不能仅凭构建机随附的清单签发。构建工具自己的 OPKG 包签名密钥与本节固件密钥无关。

## 3. 离线重建并核对签名清单

仅传送 `boot_linux-32MiB.img`、`rootfs.img`、`meta`、`manifest` 四个普通文件到签名机的空白工作目录。不要从构建机拷贝可执行程序或在签名机上运行其中的脚本。使用签名机预装的可信 `usign`、`sha256sum` 等工具。假定上一步保管的密钥目录为当前工作目录的同级 `signing-16g/`。

```bash
set -eu
umask 077
for f in boot_linux-32MiB.img rootfs.img meta manifest; do
    test -f "$f" && test ! -L "$f" || exit 1
done
test "$(stat -c %s boot_linux-32MiB.img)" = 33554432
test "$(stat -c %s rootfs.img)" = 134217728
ln boot_linux-32MiB.img boot
ln rootfs.img rootfs
printf '%s\n' '{"metadata_version":"1.1","compat_version":"1.0","supported_devices":["rockchip,rk3399pro-toybrick-prod"],"tb_layout":"tb-rk3399prod-16g-v1","version":{"dist":"Lean","target":"rockchip/armv8","board":"toybrick_tb-rk3399prod"}}' > expected-meta
cmp expected-meta meta
sha256sum boot rootfs meta > approved.manifest
cmp approved.manifest manifest
sha256sum boot rootfs meta
```

**暂停，人工逐项比对独立批准值。** 有差异、缺少批准或不确定镜像是否适用时，不要签。只有核对无误且使用同一隔离目录，才签本机重建的清单：

```bash
set -eu
umask 077
sha256sum -c approved.manifest
cmp expected-meta meta
test ! -e firmware.sig
usign -S -s ../signing-16g/firmware.sec -m approved.manifest -x firmware.sig
usign -V -p ../signing-16g/firmware.pub -m approved.manifest -x firmware.sig
```

## 4. 构建机回填并测试

只把 `firmware.sig` 带回原构建机的项目根目录，**不要再次打包或重建镜像**。下面的操作重新提取 rootfs 中的公钥和升级文件，重算清单，验证签名后才生成最终文件。不写块设备。

```bash
set -eu
bash upgrade/sign.sh signing-request attach ./firmware.sig
(cd signing-request && sha256sum -c SHA256SUMS)
python3 -B upgrade/test.py signing-request
```

确认 `signing-request/lean-tb-rk3399prod-16g-sysupgrade.bin` 通过模拟测试后，仍须在独立设备、维护窗口、机外备份和 USB 救援条件具备时做[实机预检](SAFETY.md)。`sysupgrade -T` 成功也不是实机写入或配置恢复验收。不要强刷。

## 如何验证实现而不使用正式密钥

已有主机工具、feeds、`mksquashfs`、BusyBox 的构建目录中，可用普通用户执行 `bash upgrade/test-detached.sh`。它在临时目录使用独立测试密钥和合成文件，比对本地签名与离线回填的结果，检查错误密钥、修改元数据和清单被拒绝，再执行升级模拟。测试磁盘内容不能启动；测试成功不代表正式密钥已备份或设备已迁移。
