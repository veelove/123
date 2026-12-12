#!/usr/bin/env bash
# Build a universal (arch="noarch") Synology DSM 7 SPK for qemu-guest-agent.
# qemu-ga is compiled statically inside Docker (Alpine/musl) for amd64 + arm64;
# the start script picks the matching binary at runtime.
set -euo pipefail

QEMU_VERSION="11.1.4"
PKG_VERSION="11.1.4"
BUILD="0001"
PKG_NAME="qemu-guest-agent"

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/src"
WORK="$ROOT/.build"
OUT="$ROOT/dist"

export COPYFILE_DISABLE=1

TAR_OPTS=""
if tar --version 2>/dev/null | grep -qi bsdtar; then
    TAR_OPTS="--uid 0 --gid 0 --no-xattrs"
fi

# Two modes:
#   1. no env vars  -> compile both architectures with docker buildx (local build)
#   2. BIN_AMD64/BIN_ARM64 point to prebuilt binaries -> package only (CI matrix build)
if [ -n "${BIN_AMD64:-}" ] || [ -n "${BIN_ARM64:-}" ]; then
    if [ -z "${BIN_AMD64:-}" ] || [ -z "${BIN_ARM64:-}" ]; then
        echo "错误：预编译模式需要同时设置 BIN_AMD64 和 BIN_ARM64" >&2
        exit 1
    fi
    for f in "$BIN_AMD64" "$BIN_ARM64"; do
        [ -x "$f" ] || { echo "错误：找不到可执行文件 $f" >&2; exit 1; }
    done
    PREBUILT=1
else
    command -v docker >/dev/null 2>&1 || {
        echo "错误：未找到 docker。构建 qemu-ga 需要 Docker（Docker Desktop 自带 buildx）。" >&2
        exit 1
    }
    PREBUILT=0
fi

rm -rf "$WORK"
mkdir -p "$WORK/amd64" "$WORK/arm64" "$OUT"

if [ "$PREBUILT" = "1" ]; then
    echo "==> 使用预编译 qemu-ga 二进制"
    install -m 755 "$BIN_AMD64" "$WORK/amd64/qemu-ga"
    install -m 755 "$BIN_ARM64" "$WORK/arm64/qemu-ga"
    prebuilt_copying="$(dirname "$BIN_AMD64")/qemu-ga.COPYING"
    if [ -f "$prebuilt_copying" ]; then
        cp "$prebuilt_copying" "$WORK/amd64/qemu-ga.COPYING"
    fi
else
    echo "==> 编译 qemu-ga ${QEMU_VERSION}（amd64）"
    docker buildx build \
        --platform linux/amd64 \
        --build-arg "QEMU_VERSION=${QEMU_VERSION}" \
        --output "type=local,dest=${WORK}/amd64" \
        "$ROOT/docker"

    echo "==> 编译 qemu-ga ${QEMU_VERSION}（arm64）"
    docker buildx build \
        --platform linux/arm64 \
        --build-arg "QEMU_VERSION=${QEMU_VERSION}" \
        --output "type=local,dest=${WORK}/arm64" \
        "$ROOT/docker"
fi

for arch in amd64 arm64; do
    [ -x "$WORK/$arch/qemu-ga" ] || { echo "错误：$arch 未产出 qemu-ga" >&2; exit 1; }
done

stage="$WORK/spk"
mkdir -p "$stage/pkg" "$stage/spk/conf" "$stage/spk/scripts"

install -m 755 "$WORK/amd64/qemu-ga" "$stage/pkg/qemu-ga-amd64"
install -m 755 "$WORK/arm64/qemu-ga" "$stage/pkg/qemu-ga-arm64"
if [ -f "$WORK/amd64/qemu-ga.COPYING" ]; then
    cp "$WORK/amd64/qemu-ga.COPYING" "$stage/pkg/COPYING"
fi

cp "$SRC/conf/privilege" "$stage/spk/conf/privilege"
cp "$SRC/scripts/start-stop-status" "$stage/spk/scripts/start-stop-status"
cp "$SRC/scripts/postinst" "$stage/spk/scripts/postinst"
cp "$SRC/scripts/postupgrade" "$stage/spk/scripts/postupgrade"
cp "$SRC/scripts/preuninst" "$stage/spk/scripts/preuninst"
chmod 755 "$stage/spk/scripts/"*

cat > "$stage/spk/INFO" <<EOF
package="${PKG_NAME}"
version="${PKG_VERSION}-${BUILD}"
os_min_ver="7.0-40000"
displayname="QEMU Guest Agent"
displayname_chs="QEMU Guest Agent"
displayname_cht="QEMU Guest Agent"
description="QEMU Guest Agent (qemu-ga) for DSM running as a virtual machine guest. It listens on the virtio-serial channel /dev/virtio-ports/org.qemu.guest_agent.0 and lets the hypervisor query IP addresses, freeze/thaw filesystems for snapshots, and shut down the guest cleanly."
description_chs="QEMU Guest Agent (qemu-ga) 群晖套件，适用于把 DSM 作为虚拟机运行的场景。它监听 virtio-serial 通道 /dev/virtio-ports/org.qemu.guest_agent.0，供宿主机查询 IP、快照前冻结文件系统、优雅关机等。"
description_cht="QEMU Guest Agent (qemu-ga) 群暉套件，適用於把 DSM 作為虛擬機執行的情境。它監聽 virtio-serial 通道 /dev/virtio-ports/org.qemu.guest_agent.0，供宿主機查詢 IP、快照前凍結檔案系統、優雅關機等。"
maintainer="qemu"
maintainer_url="https://github.com/qemu/qemu"
distributor="qemu"
thirdparty="yes"
arch="noarch"
silent_install="yes"
silent_uninstall="yes"
silent_upgrade="yes"
beta="no"
EOF

( cd "$stage/pkg" && tar -czf "$stage/spk/package.tgz" $TAR_OPTS --exclude='.DS_Store' . )

out_file="$OUT/${PKG_NAME}_${PKG_VERSION}-${BUILD}_noarch.spk"
( cd "$stage/spk" && tar -cf "$out_file" $TAR_OPTS INFO package.tgz conf scripts )
echo "生成: $out_file ($(du -h "$out_file" | awk '{print $1}'))"

echo
echo "全部完成，SPK 位于: $OUT"
ls -lh "$OUT"
