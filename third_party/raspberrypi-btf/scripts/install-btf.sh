#!/usr/bin/env bash
#
# Install Raspberry Pi 5 external BTF.
#
# Usage:
#   ./install-btf.sh
#   ./install-btf.sh --check
#   ./install-btf.sh --install
#   ./install-btf.sh --install --built
#
# Default mode performs read-only verification.
# Existing system files are never overwritten.
# The running kernel and boot configuration remain unchanged.

set -euo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BTF_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

kernel=$(uname -r)

supported="6.12.109+rpt-rpi-v8"

expected="20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4"

mode="--check"
source_mode="--archived"

for arg in "$@"; do
    case "$arg" in
        --check|--install)
            mode="$arg"
            ;;
        --archived|--built)
            source_mode="$arg"
            ;;
        *)
            echo "Usage: $0 [--check|--install] [--archived|--built]"
            exit 1
            ;;
    esac
done

echo '=== Running Kernel ==='

echo "$kernel"

if [[ "$kernel" != "$supported" ]]; then
    echo "ERROR: Unsupported kernel release."
    echo "Expected: $supported"
    exit 1
fi

if [[ "$(uname -m)" != "aarch64" ]]; then
    echo "ERROR: ARM64 architecture required."
    exit 1
fi

if [[ "$(getconf PAGESIZE)" != "4096" ]]; then
    echo "ERROR: Expected 4 KiB pages."
    exit 1
fi

if [[ "$source_mode" == "--built" ]]; then
    src="$HOME/Work/rpi-btf-build-6.12.109/vmlinux-${kernel}.btf"
else
    src="$BTF_ROOT/artifacts/vmlinux-${kernel}.btf"
fi

dst="/lib/modules/${kernel}/vmlinux-${kernel}"

echo
echo '=== Installation Configuration ==='

echo "Mode: $mode"
echo "Source: $src"
echo "Destination: $dst"

echo
echo '=== Verify Kernel Configuration ==='

cmp "$BTF_ROOT/configs/config.original" \
    "/boot/config-$kernel"

echo "Kernel configuration: PASS"

echo
echo '=== Verify Source BTF ==='

printf '%s  %s\n' \
    "$expected" "$src" |
    sha256sum -c -

"$SCRIPT_DIR/verify-btf.sh" --file "$src"

if [[ ! -d "/lib/modules/$kernel" ]]; then
    echo "ERROR: Kernel module directory missing."
    exit 1
fi

if [[ -L "$dst" ]]; then
    echo "ERROR: Target is a symbolic link."
    exit 1
fi

if [[ -e "$dst" ]]; then

    echo
    echo '=== Existing External BTF ==='

    if [[ ! -f "$dst" ]]; then
        echo "ERROR: Invalid existing target."
        exit 1
    fi

    ls -lh "$dst"

    if ! cmp -s "$src" "$dst"; then
        echo "ERROR: Existing BTF differs from source."
        echo "Existing file preserved."
        exit 1
    fi

    echo "File integrity: PASS"

    "$SCRIPT_DIR/verify-btf.sh" --installed

    echo "Existing BTF is identical."
    echo "Installation skipped."
    echo "Existing file preserved."

    exit 0
fi

if [[ "$mode" == "--check" ]]; then
    echo
    echo "Installation prerequisites: PASS"
    echo "External BTF is not installed."
    echo "Run ./install-btf.sh --install to install."
    exit 0
fi

echo
echo '=== Install External BTF ==='

tmp=$(sudo mktemp "/lib/modules/$kernel/.oai-btf.XXXXXX")

trap 'sudo rm -f -- "$tmp"' EXIT

sudo install -o root -g root -m 0644 \
    "$src" "$tmp"

printf '%s  %s\n' \
    "$expected" "$tmp" |
    sha256sum -c -

cmp "$src" "$tmp"

sudo ln -T -- "$tmp" "$dst"

echo
echo '=== Installed BTF File ==='

ls -lh "/lib/modules/$(uname -r)/vmlinux-$(uname -r)"

echo
echo '=== Verify File Integrity ==='

cmp "$src" "$dst"

echo 'File integrity: PASS'

echo
echo '=== Verify File Permissions ==='

test "$(stat -c '%u:%g:%a' "$dst")" = "0:0:644"

echo "File permissions: PASS"

echo
echo '=== Verify BTF Parsing ==='

pahole -F btf -C sk_buff "$dst" >/dev/null

echo 'BTF parsing: PASS'

"$SCRIPT_DIR/verify-btf.sh" --installed

echo
echo '=== Disk Space ==='

df -h /

echo
echo '========== SUMMARY =========='

echo "External BTF installation: PASS"
echo "Running kernel: UNCHANGED"
echo "Boot configuration: UNCHANGED"
echo "System reboot: NOT REQUIRED"
