#!/usr/bin/env bash
#
# Extract external BTF from a Raspberry Pi 5 vmlinux.
#
# Usage:
#   ./extract-btf.sh
#   ./extract-btf.sh /path/to/linux-6.12.109
#
# Existing output files are preserved.

set -euo pipefail

export LC_ALL=C

kernel="6.12.109+rpt-rpi-v8"

default_dir="$HOME/Work/rpi-btf-build-6.12.109/linux-6.12.109"

build_dir="${1:-$default_dir}"

if (( $# > 1 )); then
    echo "Usage: $0 [kernel-build-directory]"
    exit 1
fi

if [[ "$(uname -r)" != "$kernel" ]]; then
    echo "ERROR: Kernel release mismatch."
    exit 1
fi

if [[ "$(uname -m)" != "aarch64" ]]; then
    echo "ERROR: ARM64 architecture required."
    exit 1
fi

cd "$build_dir"

if [[ ! -s vmlinux ]]; then
    echo "ERROR: vmlinux missing or empty."
    exit 1
fi

echo '=== Verify ELF Architecture ==='

readelf -h vmlinux |
    grep -E 'Machine:[[:space:]]+AArch64'

echo '=== Verify BTF Section ==='

readelf -SW vmlinux |
    grep -E '[[:space:]]\.BTF[[:space:]]'

output="../vmlinux-$(uname -r).btf"

if [[ -e "$output" || -L "$output" ]]; then
    echo "ERROR: BTF output already exists."
    echo "$output"
    exit 1
fi

btf=$(mktemp ../.btf-extract.XXXXXX)

trap 'rm -f -- "$btf"' EXIT

echo '=== Extract BTF ==='

objcopy -O binary \
    --only-section=.BTF \
    vmlinux "$btf"

echo '=== BTF File ==='

ls -lh "$btf"

echo '=== BTF File Size ==='

stat -c '%n %s bytes' "$btf"

echo '=== BTF Header ==='

od -An -tx1 -N24 "$btf"

echo '=== SHA256 ==='

sha256sum "$btf"

echo '=== Verify BTF Size ==='

if [[ "$(stat -c %s "$btf")" -ne "$((0x4d29e4))" ]]; then
    echo "ERROR: BTF size differs from the reference build."
    exit 1
fi

magic=$(od -An -tx1 -N2 "$btf" | tr -d ' \n')

if [[ "$magic" != "9feb" ]]; then
    echo "ERROR: Invalid BTF magic."
    exit 1
fi

chmod 0644 "$btf"

ln -T -- "$btf" "$output"

echo '=== Final BTF Artifact ==='

ls -lh "$output"
sha256sum "$output"

echo 'BTF extraction: PASS'
