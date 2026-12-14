#!/usr/bin/env bash
#
# Verify Raspberry Pi 5 external BTF.
#
# Usage:
#   ./verify-btf.sh
#   ./verify-btf.sh --installed
#   ./verify-btf.sh --built
#   ./verify-btf.sh --file /path/to/file.btf
#
# Default mode verifies the archived artifact.
# This script performs read-only validation.

set -euo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BTF_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

kernel="6.12.109+rpt-rpi-v8"

expected="20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4"

mode="${1:---archived}"

case "$mode" in
    --archived)
        [[ $# -le 1 ]]
        btf="$BTF_ROOT/artifacts/vmlinux-$kernel.btf"
        ;;
    --installed)
        [[ $# -eq 1 ]]
        btf="/lib/modules/$kernel/vmlinux-$kernel"
        ;;
    --built)
        [[ $# -eq 1 ]]
        btf="$HOME/Work/rpi-btf-build-6.12.109/vmlinux-$kernel.btf"
        ;;
    --file)
        [[ $# -eq 2 ]] || {
            echo "ERROR: Missing BTF file."
            exit 1
        }
        btf="$2"
        ;;
    *)
        echo "Usage: $0 [--archived|--installed|--built|--file FILE]"
        exit 1
        ;;
esac

echo "========== External BTF Verification =========="

echo
echo '=== Running Kernel ==='

uname -r
uname -m

if [[ "$(uname -r)" != "$kernel" ]]; then
    echo "ERROR: Kernel release mismatch."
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

if [[ ! -f "$btf" || ! -s "$btf" || -L "$btf" ]]; then
    echo "ERROR: Missing or invalid BTF file."
    echo "$btf"
    exit 1
fi

echo
echo '=== BTF File ==='

ls -lh "$btf"

echo
echo '=== BTF File Size ==='

stat -c '%n %s bytes' "$btf"

test "$(stat -c %s "$btf")" -eq "$((0x4d29e4))"

echo 'BTF size: PASS'

echo
echo '=== BTF Header ==='

od -An -tx1 -N24 "$btf"

magic=$(od -An -tx1 -N2 "$btf" | tr -d ' \n')

test "$magic" = "9feb"

echo 'BTF magic: PASS'

echo
echo '=== SHA256 Verification ==='

printf '%s  %s\n' \
    "$expected" "$btf" |
    sha256sum -c -

echo
echo '=== BTF Parsing Test ==='

passed=0
failed=0

for type in task_struct sk_buff net_device bpf_map; do

    echo "========== $type =========="

    if definition=$(pahole -F btf -C "$type" "$btf") &&
        grep -Eq "^struct ${type}[[:space:]]*\{" \
            <<< "$definition"; then

        echo "$type: PASS"
        passed=$((passed + 1))
    else
        echo "$type: FAIL"
        failed=$((failed + 1))
    fi
done

echo
echo '=== BTF Structure Example ==='

pahole -F btf -C sk_buff "$btf" |
    sed -n '1,20p'

echo
echo '========== SUMMARY =========='

echo "BTF file: $btf"
echo "Structures passed: $passed/4"
echo "Structures failed: $failed/4"

if (( failed != 0 || passed != 4 )); then
    echo "External BTF verification: FAIL"
    exit 1
fi

echo "External BTF verification: PASS"
