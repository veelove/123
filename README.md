# qemu-ga-DSM

把 [QEMU Guest Agent](https://github.com/qemu/qemu)（`qemu-ga`）打包成群晖 DSM 7.x 套件，适用于把 DSM 作为虚拟机客户机运行的场景。

- `arch="noarch"` 单包，内含 `qemu-ga-amd64` / `qemu-ga-arm64`，运行时按 CPU 自动选择
- 静态链接（Alpine/musl），不依赖 DSM 的 glibc 版本与 Entware
- 以 root 运行，监听 virtio-serial 通道 `/dev/virtio-ports/org.qemu.guest_agent.0`
- 支持宿主机查询 IP、快照前 freeze/thaw 文件系统、优雅关机
- 无 Web UI，因此不出现在 DSM 主菜单，只在套件中心管理

## 构建

需要 Docker（Docker Desktop 自带 buildx），在 Apple Silicon 上会通过模拟构建 amd64。

```bash
bash build.sh
```

流程：Docker 内下载 QEMU 11.1.4 源码 → `./configure --static --disable-system --disable-user --enable-guest-agent` → `make qemu-ga` → 提取 amd64/arm64 静态二进制 → 打成 noarch SPK。

已有编译好的二进制时，可以跳过编译只打包：

```bash
BIN_AMD64=/path/to/amd64/qemu-ga BIN_ARM64=/path/to/arm64/qemu-ga bash build.sh
```

GitHub Actions（`.github/workflows/build-qemu-ga.yml`）采用这种方式：amd64 在 `ubuntu-latest`、arm64 在原生 `ubuntu-24.04-arm` 上各自编译，再由 packaging job 合成 SPK，避免 QEMU 模拟导致 RUN 步骤异常。

产物：

```text
dist/qemu-guest-agent_11.1.4-0001_noarch.spk
```

首次构建需要下载源码并编译两次，耗时较长；`.build/` 为中间产物。

## 安装

1. 套件中心 → 手动安装 → 选择 `dist/` 下的 SPK
2. 第三方未签名套件，提示「未知发行者」时继续
3. 安装后套件会自动启动；若宿主机尚未挂载 guest agent 通道，日志会提示且启动失败，挂载后重启套件即可

## 宿主机配置

libvirt / KVM 需要在虚拟机里添加 virtio-serial 通道：

```xml
<channel type='unix'>
  <target type='virtio' name='org.qemu.guest_agent.0'/>
</channel>
```

Proxmox VE：虚拟机 → 选项 → QEMU Guest Agent → 勾选「使用 QEMU 代理」，重启虚拟机。

验证：

```bash
virsh qemu-agent-command <vm-name> '{"execute":"guest-info"}'
```

Synology VMM 目前不提供自定义 virtio-serial 通道，若用 VMM 承载 DSM，本套件无法连接（这是宿主机限制，不是套件问题）。

## 运行数据

| 路径 | 内容 |
| --- | --- |
| `/var/packages/qemu-guest-agent/var/qemu-ga.log` | 运行日志（超过 5MB 自动轮转） |
| `/var/packages/qemu-guest-agent/var/qemu-ga.pid` | 进程 PID |

## 卸载

套件中心卸载即会停止进程并删除 `var` 目录，重装为全新状态。

## 目录结构

```text
.
├── build.sh                    # 调用 Docker 编译并打包 SPK
├── docker
│   └── Dockerfile              # Alpine 内静态编译 qemu-ga
├── src
│   ├── conf
│   │   └── privilege           # run-as: root
│   └── scripts
│       ├── start-stop-status   # 校验 virtio-serial 通道后启动 qemu-ga
│       ├── postinst
│       ├── postupgrade
│       └── preuninst           # 停止并清理运行时数据
└── dist/                       # 构建产物（git 忽略）
```

## 声明

本仓库只包含打包脚本，不修改 QEMU 源码。QEMU 采用 GPLv2 协议，套件内附 `COPYING`。
