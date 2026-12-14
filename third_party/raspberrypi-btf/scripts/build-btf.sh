#!/usr/bin/env bash
#
# Build Raspberry Pi 5 vmlinux with BTF information.
#
# Reference platform:
#   Raspberry Pi 5
#   Debian 12 Bookworm
#   ARM64
#   Linux 6.12.109+rpt-rpi-v8
#
# Usage:
#   ./build-btf.sh
#   ./build-btf.sh --check
#   ./build-btf.sh --build
#
# Default mode performs read-only validation.
#
# The build runs in the background using the original
# validated low-priority single-job compilation command.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BTF_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

KERNEL_VERSION="6.12.109"
KERNEL_RELEASE="6.12.109+rpt-rpi-v8"

BTF_BUILD="$HOME/Work/rpi-btf-build-6.12.109"

SOURCE_DIR="$BTF_BUILD/linux-$KERNEL_VERSION"

DSC="$BTF_ROOT/sources/linux_6.12.109-1+rpt1.dsc"

ORIGINAL_CONFIG="$BTF_ROOT/configs/config.original"
REFERENCE_CONFIG="$BTF_ROOT/configs/config.btf"

MODE="${1:---check}"

if (( $# > 1 )); then
    echo "Usage: $0 [--check|--build]"
    exit 1
fi

case "$MODE" in
    --check|--build)
        ;;
    *)
        echo "Usage: $0 [--check|--build]"
        exit 1
        ;;
esac

echo "========== Raspberry Pi BTF Build =========="

echo
echo "=== Build Environment ==="

echo "Mode: $MODE"
echo "Architecture: $(uname -m)"
echo "Running kernel: $(uname -r)"
echo "Target kernel: $KERNEL_RELEASE"
echo "CPU cores: $(nproc)"
echo "Page size: $(getconf PAGESIZE)"
echo "Component directory: $BTF_ROOT"
echo "Build directory: $BTF_BUILD"

if [[ "$EUID" -eq 0 ]]; then
    echo "ERROR: Run the build as a regular user."
    exit 1
fi

if [[ "$(uname -m)" != "aarch64" ]]; then
    echo "ERROR: ARM64 architecture required."
    exit 1
fi

if [[ "$(uname -r)" != "$KERNEL_RELEASE" ]]; then
    echo "ERROR: Running kernel version mismatch."
    exit 1
fi

if [[ "$(getconf PAGESIZE)" != "4096" ]]; then
    echo "ERROR: Expected a 4 KiB page size."
    exit 1
fi

echo
# OAI-PI Git LFS source archive preflight

echo
echo "=== Verify Git LFS Source Archive ==="

archive="$BTF_ROOT/sources/linux_6.12.109.orig.tar.xz"

expected_archive_sha256="5484e552a334e15019f4aeba89e5b58f04651cf2f4e24e04de9f152f1c38e3fa"

show_lfs_recovery() {
    echo
    echo "Retrieve the complete kernel source archive."
    echo
    echo "Install Git LFS on Debian or Ubuntu:"
    echo
    echo "  sudo apt-get update"
    echo "  sudo apt-get install -y git-lfs"
    echo "  git lfs install"
    echo
    echo "From the existing repository, run:"
    echo
    echo "  git lfs pull"
    echo
    echo "Then retry the build environment check."
}

if [[ ! -f "$archive" || ! -s "$archive" ]]; then
    echo "ERROR: Kernel source archive is missing or empty."
    show_lfs_recovery
    exit 1
fi

if head -c 256 "$archive" |
    grep -aFq 'version https://git-lfs.github.com/spec/v1'; then

    echo "ERROR: Git LFS pointer detected."
    echo "The complete kernel source archive is unavailable."
    echo "File: $archive"

    show_lfs_recovery
    exit 1
fi

echo "Archive: $archive"

stat -c 'Archive size: %s bytes' "$archive"

if ! printf '%s  %s\n' \
    "$expected_archive_sha256" "$archive" |
    sha256sum -c -; then

    echo "ERROR: Kernel source archive checksum mismatch."
    echo "Verify the source archive before continuing."
    exit 1
fi

echo "Complete kernel source archive: PASS"

echo "=== Verify Build Dependencies ==="

"$SCRIPT_DIR/install-dependencies.sh" --check

echo
echo "=== Verify Source Integrity ==="

(
    cd "$BTF_ROOT"
    sha256sum -c SHA256SUMS
)

echo
echo "=== Verify Kernel Configuration ==="

test -s "$ORIGINAL_CONFIG"
test -s "$REFERENCE_CONFIG"
test -s "$DSC"

cmp "$ORIGINAL_CONFIG" "/boot/config-$KERNEL_RELEASE"

echo "Original kernel configuration: PASS"

grep -qx 'CONFIG_DEBUG_INFO=y' "$REFERENCE_CONFIG"
grep -qx 'CONFIG_DEBUG_INFO_DWARF4=y' "$REFERENCE_CONFIG"
grep -qx 'CONFIG_DEBUG_INFO_BTF=y' "$REFERENCE_CONFIG"
grep -qx 'CONFIG_ARM64_4K_PAGES=y' "$REFERENCE_CONFIG"

echo "Reference BTF configuration: PASS"

echo
echo "=== Available Resources ==="

free -h
df -h "$HOME"

echo
echo "=== Original Compilation Command ==="

cat <<'COMMAND'
nohup nice -n 15 ionice -c 3 \
  make -j1 vmlinux \
  > ../btf-build.log 2>&1 </dev/null &
COMMAND

if [[ "$MODE" == "--check" ]]; then
    echo
    echo "========== SUMMARY =========="
    echo "Architecture verification: PASS"
    echo "Kernel verification: PASS"
    echo "Dependency verification: PASS"
    echo "Source integrity: PASS"
    echo "Configuration verification: PASS"
    echo "Compilation: NOT STARTED"
    exit 0
fi

echo
echo "=== Prepare Independent Build Workspace ==="

if [[ -e "$BTF_BUILD" || -L "$BTF_BUILD" ]]; then
    echo "ERROR: Build workspace already exists."
    echo "$BTF_BUILD"
    echo "Preserving existing build files."
    exit 1
fi

mkdir -p "$HOME/Work"
mkdir "$BTF_BUILD"

cd "$BTF_BUILD"

echo
echo "=== Extract Kernel Source ==="

nice -n 15 ionice -c 3 \
    dpkg-source -x \
    "$DSC" \
    "linux-$KERNEL_VERSION"

cd "$SOURCE_DIR"

test -s Makefile
test -x scripts/config
test -s COPYING

echo
echo "=== Prepare Original Kernel Configuration ==="

cp "$ORIGINAL_CONFIG" .config
cp .config .config.original

echo
echo "=== Enable DWARF and BTF ==="

./scripts/config \
    --disable DEBUG_INFO_NONE \
    --enable DEBUG_INFO_DWARF4 \
    --disable DEBUG_INFO_REDUCED \
    --disable DEBUG_INFO_SPLIT \
    --enable DEBUG_INFO_BTF

make olddefconfig

echo
echo "=== Kernel Configuration Changes ==="

./scripts/diffconfig .config.original .config

echo
echo "=== Verify Generated Configuration ==="

grep -qx 'CONFIG_DEBUG_INFO=y' .config
grep -qx 'CONFIG_DEBUG_INFO_DWARF4=y' .config
grep -qx 'CONFIG_DEBUG_INFO_BTF=y' .config
grep -qx 'CONFIG_ARM64_4K_PAGES=y' .config

echo "Generated BTF configuration: PASS"

echo
echo "=== Compare Reference Configuration ==="

./scripts/diffconfig \
    "$REFERENCE_CONFIG" .config \
    > ../config-differences.log

if [[ -s ../config-differences.log ]]; then
    cat ../config-differences.log
    echo "ERROR: Configuration differs from reference."
    echo "Review the differences before compiling."
    exit 1
fi

echo "Reference configuration comparison: PASS"

echo
echo "=== Start Background Kernel Compilation ==="

nohup nice -n 15 ionice -c 3 \
  make -j1 vmlinux \
  > ../btf-build.log 2>&1 </dev/null &

BUILD_PID=$!

echo "$BUILD_PID" > ../btf-build.pid

sleep 2

if ! kill -0 "$BUILD_PID" 2>/dev/null; then
    echo "ERROR: Compilation process exited early."
    tail -n 30 ../btf-build.log
    exit 1
fi

echo
echo "========== BUILD STARTED =========="

echo "Build PID: $BUILD_PID"
echo "Build directory: $SOURCE_DIR"
echo "Build log: $BTF_BUILD/btf-build.log"
echo "Target: vmlinux"
echo "Parallel jobs: 1"
echo "CPU nice level: 15"
echo "I/O priority: idle"

echo
echo "Monitor compilation with:"
echo "tail -f \"$BTF_BUILD/btf-build.log\""

echo
echo "Compilation is running in the background."
echo "BTF extraction has not been performed."
echo "The running kernel remains unchanged."
