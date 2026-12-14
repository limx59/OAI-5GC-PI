#!/usr/bin/env bash
#
# Raspberry Pi 5 external BTF build dependencies.
#
# Reference environment:
#   Debian GNU/Linux 12 (Bookworm)
#   ARM64
#   Linux 6.12.109+rpt-rpi-v8
#
# Original installation command:
#   sudo apt install --no-remove pahole libelf-dev dpkg-dev
#
# Usage:
#   ./install-dependencies.sh
#   ./install-dependencies.sh --check
#   ./install-dependencies.sh --install
#
# Default mode is read-only.

set -euo pipefail

MODE="${1:---check}"

if (( $# > 1 )); then
    echo "Usage: $0 [--check|--install]"
    exit 1
fi

case "$MODE" in
    --check|--install)
        ;;
    *)
        echo "Usage: $0 [--check|--install]"
        exit 1
        ;;
esac

BTF_PACKAGES=(
    pahole
    libelf-dev
    dpkg-dev
)

BUILD_TOOLS=(
    gcc
    make
    ld
    objcopy
    readelf
    bc
    bison
    flex
    python3
    xz
    nice
    ionice
    nohup
    sha256sum
)

BTF_TOOLS=(
    pahole
    dpkg-source
)

echo "========== Raspberry Pi BTF Dependencies =========="

echo
echo "=== System Information ==="

echo "Mode: $MODE"
echo "Architecture: $(uname -m)"
echo "Kernel: $(uname -r)"
echo "CPU cores: $(nproc)"
echo "Page size: $(getconf PAGESIZE)"

if [[ "$(uname -m)" != "aarch64" ]]; then
    echo "ERROR: This procedure targets ARM64."
    exit 1
fi

if ! command -v dpkg-query >/dev/null 2>&1; then
    echo "ERROR: dpkg-query is required."
    exit 1
fi

echo
echo "=== Available Resources ==="

free -h
df -h "$HOME"

echo
echo "=== Standard Build Tools ==="

missing_tools=()

for tool in "${BUILD_TOOLS[@]}"; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '%-20s %s\n' \
            "$tool" "$(command -v "$tool")"
    else
        printf '%-20s %s\n' "$tool" "MISSING"
        missing_tools+=("$tool")
    fi
done

echo
echo "=== Standard Development Headers ==="

if [[ -r /usr/include/openssl/ssl.h ]]; then
    echo "OpenSSL headers: PASS"
else
    echo "OpenSSL headers: MISSING"
    missing_tools+=("libssl-dev")
fi

echo
echo "=== BTF-specific Packages ==="

missing_packages=()

for package in "${BTF_PACKAGES[@]}"; do

    status=$(dpkg-query -W \
        -f='${Status}' "$package" 2>/dev/null || true)

    if [[ "$status" == "install ok installed" ]]; then

        version=$(dpkg-query -W \
            -f='${Version}' "$package")

        printf '%-20s %-12s %s\n' \
            "$package" "INSTALLED" "$version"
    else
        printf '%-20s %s\n' "$package" "MISSING"
        missing_packages+=("$package")
    fi
done

if (( ${#missing_tools[@]} > 0 )); then
    echo
    echo "ERROR: Missing standard build dependencies."
    printf '%s\n' "${missing_tools[@]}"
    echo "See README section 8.2.1."
    exit 2
fi

if (( ${#missing_packages[@]} > 0 )); then

    echo
    echo "Missing BTF packages: ${missing_packages[*]}"

    if [[ "$MODE" == "--check" ]]; then
        echo "Run ./install-dependencies.sh --install"
        exit 2
    fi

    echo
    echo "=== Install BTF Dependencies ==="

    sudo apt install --no-remove \
        "${missing_packages[@]}"

    for package in "${BTF_PACKAGES[@]}"; do
        status=$(dpkg-query -W \
            -f='${Status}' "$package")

        if [[ "$status" != "install ok installed" ]]; then
            echo "ERROR: Installation failed: $package"
            exit 1
        fi
    done
else
    echo
    echo "All BTF-specific packages are already installed."
fi

echo
echo "=== Verify BTF Tools ==="

for tool in "${BTF_TOOLS[@]}"; do

    if command -v "$tool" >/dev/null 2>&1; then
        printf '%-20s %s\n' \
            "$tool" "$(command -v "$tool")"
    else
        echo "ERROR: Missing executable: $tool"
        exit 1
    fi
done

echo
echo "=== Tool Versions ==="

gcc --version | sed -n '1p'
make --version | sed -n '1p'
ld --version | sed -n '1p'
objcopy --version | sed -n '1p'
pahole --version
dpkg-source --version | sed -n '1p'
python3 --version

echo
echo "========== SUMMARY =========="

echo "Standard build tools: PASS"
echo "BTF-specific packages: PASS"
echo "BTF generation tools: PASS"
echo "BTF dependency verification: PASS"
