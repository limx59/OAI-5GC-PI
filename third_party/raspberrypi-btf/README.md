# Raspberry Pi 5 External BTF Support

<!-- OAI-PI-GIT-LFS-GUIDE -->

> **Important — Git LFS Requirement**
>
> This repository uses Git Large File Storage (Git LFS)
> to distribute the complete Raspberry Pi Linux kernel
> source archive.
>
> Git LFS is required when retrieving the complete
> kernel source archive from GitLab for BTF compilation.
>
> Without Git LFS, the downloaded archive may contain
> only a small text pointer instead of the actual
> kernel source package.
>
> Git LFS is optional for developers using the
> precompiled BTF artifact or other project components
> that do not depend on the kernel source archive.

## Git LFS Requirements and Troubleshooting

### When Is Git LFS Required?

| Operation | Git LFS required |
|---|---|
| Read project documentation | No |
| Deploy K3s | No |
| Deploy Cilium using existing artifacts | No |
| Deploy NVIDIA Device Plugin | No |
| Install the precompiled external BTF | No |
| Verify the installed external BTF | No |
| Download the complete kernel source from GitLab | Yes |
| Extract the kernel source retrieved through Git LFS | Full archive required |
| Rebuild BTF from the distributed source | Full archive required |

Once the complete source archive has been downloaded,
Git LFS is no longer required for local kernel compilation.

### Files Managed by Git LFS

The following kernel source archive is managed by Git LFS.

```text
third_party/raspberrypi-btf/sources/linux_6.12.109.orig.tar.xz
```

| Property | Value |
|---|---|
| Source version | Linux 6.12.109 |
| Archive format | XZ compressed tar archive |
| Approximate size | 142 MiB |
| Storage mechanism | Git LFS |

The expected SHA256 digest is:

```text
5484e552a334e15019f4aeba89e5b58f04651cf2f4e24e04de9f152f1c38e3fa
```

All other files in this component are stored as
regular Git objects.

### Scenario A — Clone with Git LFS

Install Git LFS before cloning the repository.

```bash
sudo apt-get update

sudo apt-get install -y git git-lfs

git lfs install

git lfs version
```

Clone the development branch.

```bash
git clone --branch k3s \
  https://gitlab.com/limx59/oai-5gc-pi.git

cd oai-5gc-pi

git lfs pull
```

A correctly configured Git LFS client normally downloads
the required objects during checkout.

The explicit pull command also retrieves missing LFS
objects for the current checkout.

### Scenario B — Repository Already Cloned

An existing checkout can be repaired without cloning
the entire repository again.

Run the following commands from the repository root.

```bash
sudo apt-get update

sudo apt-get install -y git-lfs

git lfs install

git lfs pull
```

Verify tracked LFS objects.

```bash
git lfs ls-files --long
```

Verify the source archive and all reference files.

```bash
(
  set -eu

  cd third_party/raspberrypi-btf

  ls -lh sources/

  sha256sum -c SHA256SUMS
)
```

### Scenario C — Use Precompiled BTF without Git LFS

Developers who only need the precompiled external BTF
can skip downloading the large kernel source archive.

The following example intentionally skips automatic
LFS object downloads during cloning.

```bash
GIT_LFS_SKIP_SMUDGE=1 \
  git clone --branch k3s \
  https://gitlab.com/limx59/oai-5gc-pi.git

cd oai-5gc-pi/third_party/raspberrypi-btf

export BTF_ROOT="$PWD"
```

Install the BTF parsing utility.

```bash
sudo apt install --no-remove pahole
```

Verify the precompiled artifact independently.

```bash
./scripts/verify-btf.sh
```

Check installation prerequisites.

```bash
./scripts/install-btf.sh --check
```

Install the precompiled BTF.

```bash
./scripts/install-btf.sh --install
```

Verify the installed artifact.

```bash
./scripts/verify-btf.sh --installed
```

The full `SHA256SUMS` verification includes the kernel
source archive and will report a mismatch if that archive
has intentionally been skipped.

Use the artifact-specific verification script when
following the precompiled deployment workflow.

### Detect a Git LFS Pointer File

Run the following commands from the repository root.

```bash
(
  set -eu

  archive="third_party/raspberrypi-btf/sources/linux_6.12.109.orig.tar.xz"

  ls -lh "$archive"

  stat -c '%n %s bytes' "$archive"

  if head -c 256 "$archive" |
      grep -aFq 'version https://git-lfs.github.com/spec/v1'; then
      echo "Git LFS pointer detected."
      echo "Run git lfs pull."
      exit 1
  fi

  printf '%s  %s\n' \
    '5484e552a334e15019f4aeba89e5b58f04651cf2f4e24e04de9f152f1c38e3fa' \
    "$archive" | sha256sum -c -

  echo "Complete kernel source archive: PASS"
)
```

### Common Git LFS Problems

| Symptom | Possible cause | Resolution |
|---|---|---|
| Archive is approximately 130 bytes | LFS pointer only | Run `git lfs pull` |
| Git reports that lfs is unavailable | Git LFS is missing | Install `git-lfs` |
| SHA256 verification fails | Missing or corrupted archive | Retrieve and verify the LFS object |
| XZ extraction fails | Incomplete or invalid archive | Verify the archive checksum |
| LFS download authentication fails | GitLab credentials or access | Verify GitLab access |
| LFS download is rejected | Server storage or transfer restrictions | Check GitLab project storage and access |

### Automatic Build Protection

The automated build script detects missing kernel
source archives and Git LFS pointer files before
starting kernel compilation.

Run the read-only validation.

```bash
./scripts/build-btf.sh --check
```

If a pointer file is detected, the script stops and
prints recovery instructions.

The script does not automatically install Git LFS,
download source archives or modify the Git checkout.

This directory provides the Raspberry Pi Linux kernel
source package, kernel configuration files, precompiled
BPF Type Format (BTF) metadata and reproducible build
instructions used in the OAI-Pi experimental environment.

The objective is to provide external BTF metadata for
compatible eBPF userspace applications while preserving
the existing Raspberry Pi operating system and boot kernel.

The procedure was developed during the integration of
a Raspberry Pi 5 ARM64 worker into a heterogeneous K3s
cluster running Cilium.

> **Important:** The precompiled artifact is specific to
> the validated kernel version and configuration.
> Do not reuse it with an unrelated kernel build.

## Complete Kernel Source Distribution

This repository includes the complete Linux kernel source
package used to generate the Raspberry Pi 5 external BTF
artifact for the OAI-Pi K3s infrastructure.

The source code is distributed in its original Debian
source package format.

Developers can extract the full kernel source tree,
inspect the Raspberry Pi patches, modify kernel source
files and reproduce the BTF build procedure.

### Included Source Archives

| File | Approximate size | Description |
|---|---:|---|
| `sources/linux_6.12.109.orig.tar.xz` | 142 MiB | Original Linux kernel source archive |
| `sources/linux_6.12.109-1+rpt1.debian.tar.xz` | 2.5 MiB | Debian packaging and Raspberry Pi patches |
| `sources/linux_6.12.109-1+rpt1.dsc` | 19 KiB | Debian source package description |
| `configs/config.original` | 245 KiB | Original Raspberry Pi kernel configuration |
| `configs/config.btf` | 245 KiB | BTF-enabled kernel configuration |
| `artifacts/vmlinux-6.12.109+rpt-rpi-v8.btf` | 4.9 MiB | Precompiled external BTF |

The original kernel source archive is managed by Git LFS.

The remaining source package files, configurations,
automation scripts and documentation are managed by Git.

### Source Distribution Architecture

```mermaid
flowchart TD
    A[GitLab Repository] --> B[Git LFS]
    A --> C[Debian Packaging]
    A --> D[Kernel Configurations]
    B --> E[Original Linux Source]
    C --> F[DSC and Raspberry Pi Patches]
    E --> G[dpkg-source Extraction]
    F --> G
    G --> H[Complete Patched Kernel Source]
    H --> I[Kernel Development]
    H --> J[BTF Build]
    D --> J
    J --> K[vmlinux]
    K --> L[External BTF Artifact]
```

### Download the Complete Source Package

Install Git and Git LFS.

```bash
sudo apt-get update

sudo apt-get install -y git git-lfs

git lfs install
```

Clone the K3s branch into a new working directory.

```bash
git clone --branch k3s \
  https://gitlab.com/limx59/oai-5gc-pi.git

cd oai-5gc-pi

git lfs pull

export BTF_ROOT="$PWD/third_party/raspberrypi-btf"

cd "$BTF_ROOT"
```

Verify that the actual source archive has been downloaded.

```bash
ls -lh sources/

git lfs ls-files

file sources/linux_6.12.109.orig.tar.xz

sha256sum -c SHA256SUMS
```

A small text file containing a Git LFS pointer indicates
that the actual archive has not been retrieved.

All six checksum entries must pass before proceeding.

### Manual Source Extraction for Development

Developers who want to inspect or modify the kernel
source can extract it independently of the automated
BTF compilation workflow.

Install the source extraction tools.

```bash
sudo apt install --no-remove dpkg-dev xz-utils
```

Use a separate development workspace.

```bash
(
  set -eu

  : "${BTF_ROOT:?Set BTF_ROOT to the component directory}"

  cd "$BTF_ROOT"

  sha256sum -c SHA256SUMS

  workspace="$HOME/Work/rpi-linux-source-6.12.109"

  mkdir -p "$workspace"

  cd "$workspace"

  if [ -e linux-6.12.109 ] || [ -L linux-6.12.109 ]; then
      echo "Existing source directory detected."
      exit 1
  fi

  nice -n 15 ionice -c 3 \
    dpkg-source -x \
    "$BTF_ROOT/sources/linux_6.12.109-1+rpt1.dsc" \
    linux-6.12.109

  cd linux-6.12.109

  test -s Makefile
  test -s COPYING
  test -x scripts/config
  test -d arch/arm64
  test -d kernel/bpf

  echo "Kernel source extraction: PASS"

  pwd
  du -sh .
  ls -lh
)
```

The Debian source extraction process reconstructs
the kernel source tree with the patches specified
by the Debian source package.

Keep the `.dsc`, `.orig.tar.xz` and `.debian.tar.xz`
files together in the same source archive directory.

Extracting only the original `.orig.tar.xz` archive
omits the Debian packaging and associated patches.

Review the source provenance and signature limitations
in Section 16 before building third-party source code.

### Inspect the Extracted Kernel Source

```bash
cd "$HOME/Work/rpi-linux-source-6.12.109/linux-6.12.109"

ls -lh

ls -lh arch/arm64/

ls -lh kernel/bpf/

ls -lh tools/bpf/

ls -lh scripts/

ls -lh debian/patches/
```

Inspect the kernel BTF implementation.

```bash
cd "$HOME/Work/rpi-linux-source-6.12.109/linux-6.12.109"

ls -lh kernel/bpf/btf.c

ls -lh include/linux/btf.h

ls -lh include/uapi/linux/btf.h
```

Inspect the Raspberry Pi packaging patches.

```bash
cd "$HOME/Work/rpi-linux-source-6.12.109/linux-6.12.109"

cat debian/patches/series

du -sh debian/patches/
```

### Automatic Source Extraction and Compilation

The automated build script performs source extraction
internally.

Manual extraction is optional.

The automated workflow performs the following operations.

1. Verify the running kernel and ARM64 architecture.
2. Verify build dependencies.
3. Verify the SHA256 source archive checksums.
4. Create an independent build workspace.
5. Extract the Debian kernel source package.
6. Apply the packaged Raspberry Pi kernel patches.
7. Restore the original kernel configuration.
8. Enable DWARF4 and BTF generation.
9. Run `make olddefconfig`.
10. Compare the generated configuration with the reference.
11. Start low-priority background compilation.

Run the automated checks.

```bash
cd "$BTF_ROOT"

./scripts/install-dependencies.sh --check

./scripts/build-btf.sh --check
```

After satisfying all prerequisites, start compilation.

```bash
cd "$BTF_ROOT"

./scripts/build-btf.sh --build
```

The build script automatically executes `dpkg-source -x`
before kernel configuration and compilation.

### Workspace Separation

| Directory | Purpose |
|---|---|
| `third_party/raspberrypi-btf/sources/` | Original source archives |
| `third_party/raspberrypi-btf/configs/` | Reference kernel configurations |
| `third_party/raspberrypi-btf/artifacts/` | Precompiled BTF artifact |
| `~/Work/rpi-linux-source-6.12.109/` | Optional manual source development |
| `~/Work/rpi-btf-build-6.12.109/` | Automated compilation workspace |

Manual source inspection and automated compilation
use independent working directories.

Changes made to the manual development tree are not
automatically included in the automated reference build.

Generated kernel object files, intermediate archives,
debugging files and compiled kernel ELF files remain
outside the Git repository.

For extraction, installation and verification of the
resulting BTF artifact, see the
[External BTF Automation Guide](AUTOMATION.md).

## Automated Deployment

This component provides automated scripts for building,
extracting, validating and installing external BTF data
on Raspberry Pi 5.

For complete automated deployment instructions, see the
**[External BTF Automation Guide](AUTOMATION.md)**.

### Available Automation Scripts

| Script | Description |
|---|---|
| [install-dependencies.sh](scripts/install-dependencies.sh) | Verify and install build dependencies |
| [build-btf.sh](scripts/build-btf.sh) | Extract kernel sources, configure and compile vmlinux |
| [extract-btf.sh](scripts/extract-btf.sh) | Extract raw BTF from the compiled kernel |
| [verify-btf.sh](scripts/verify-btf.sh) | Validate checksums and kernel data structures |
| [install-btf.sh](scripts/install-btf.sh) | Install external BTF with overwrite protection |

### Quick Start Using Precompiled BTF

Run the following commands from the repository root
after downloading the Git LFS objects.

```bash
cd third_party/raspberrypi-btf

export BTF_ROOT="$PWD"

sha256sum -c SHA256SUMS

sudo apt install --no-remove pahole

./scripts/verify-btf.sh

./scripts/install-btf.sh --check
```

After successful verification, install the artifact.

```bash
cd "$BTF_ROOT"

./scripts/install-btf.sh --install

./scripts/verify-btf.sh --installed
```

### Quick Start Building from Source

Check the development environment and dependencies.

```bash
cd "$BTF_ROOT"

./scripts/install-dependencies.sh --check

./scripts/build-btf.sh --check
```

Start background compilation.

```bash
./scripts/build-btf.sh --build
```

Monitor the compilation process.

```bash
tail -f "$HOME/Work/rpi-btf-build-6.12.109/btf-build.log"
```

After confirming successful compilation, extract and
verify the generated artifact.

```bash
cd "$BTF_ROOT"

./scripts/extract-btf.sh

./scripts/verify-btf.sh --built
```

Install the verified artifact.

```bash
./scripts/install-btf.sh --install --built

./scripts/verify-btf.sh --installed
```

### Reference Platform

| Parameter | Value |
|---|---|
| Hardware | Raspberry Pi 5 |
| Architecture | ARM64 |
| Kernel | 6.12.109+rpt-rpi-v8 |
| Operating system | Debian 12 Bookworm |
| Page size | 4 KiB |
| BTF size | 5,056,996 bytes |
| Reference compilation time | Approximately 70 minutes |

The automation targets the validated kernel release
and configuration. Other environments may require
regeneration and independent validation of the BTF artifact.

The manual deployment procedure remains available
in the following sections.

## Table of Contents

- [1. Background](#1-background)
- [2. Architecture](#2-architecture)
- [3. Validated Environment](#3-validated-environment)
- [4. Directory Contents](#4-directory-contents)
- [5. Download the Source Package](#5-download-the-source-package)
- [6. Check Kernel Compatibility](#6-check-kernel-compatibility)
- [7. Option A - Install Precompiled BTF](#7-option-a---install-precompiled-btf)
- [8. Option B - Build BTF from Source](#8-option-b---build-btf-from-source)
- [9. Verify the BTF Artifact](#9-verify-the-btf-artifact)
- [10. Cilium Integration](#10-cilium-integration)
- [11. Reboot and Persistence](#11-reboot-and-persistence)
- [12. Kernel Upgrade](#12-kernel-upgrade)
- [13. Troubleshooting](#13-troubleshooting)
- [14. Uninstallation](#14-uninstallation)
- [15. Validation Results](#15-validation-results)
- [16. Source Provenance and Licensing](#16-source-provenance-and-licensing)
- [17. References](#17-references)

## 1. Background

### 1.1 What Is BTF?

BPF Type Format is a compact representation of type
information associated with BPF programs and Linux
kernel data structures.

BTF describes information such as:

- Kernel structures.
- Structure members and offsets.
- Data types.
- Function prototypes.
- Enumerations.
- Type relationships.

Compatible eBPF applications can use BTF metadata
to interpret kernel data structures and perform
Compile Once - Run Everywhere (CO-RE) relocations.

### 1.2 Raspberry Pi Kernel Limitation

The Raspberry Pi kernel used in this experiment
was distributed with debugging information disabled.

The original kernel configuration included:

```text
CONFIG_DEBUG_INFO_NONE=y
CONFIG_BPF=y
CONFIG_BPF_SYSCALL=y
CONFIG_BPF_JIT=y
CONFIG_CGROUP_BPF=y
```

Native kernel BTF was unavailable at:

```text
/sys/kernel/btf/vmlinux
```

The experiment retained the existing kernel and
generated a separate external BTF artifact.

### 1.3 Design Objectives

- Preserve the running Raspberry Pi kernel.
- Preserve the existing boot configuration.
- Avoid installing replacement kernel modules.
- Retain the original Raspberry Pi kernel sources.
- Provide reproducible BTF compilation instructions.
- Provide an independently distributed BTF artifact.
- Support heterogeneous Kubernetes experiments.

### 1.4 Scope and Limitations

External BTF can provide kernel type information
to userspace applications that support loading
external metadata.

It does not enable CONFIG_DEBUG_INFO_BTF in the
running kernel.

It does not create native kernel BTF under sysfs.

It cannot automatically replace kernel-side BTF
functionality required by some eBPF features.

Compatibility depends on the running kernel,
the generated metadata and the consuming application.

## 2. Architecture

### 2.1 BTF Build Architecture

```mermaid
flowchart TD
    A["Raspberry Pi Kernel Source"]
    B["Debian and Raspberry Pi Patches"]
    C["Original Kernel Configuration"]

    D["Prepared Kernel Source Tree"]
    E["Enable DWARF4 and BTF"]
    F["Build vmlinux ELF"]
    G["Generate BTF with pahole"]
    H["Extract .BTF with objcopy"]
    I["Validate External BTF"]
    J["Install Version-Specific BTF"]

    A --> D
    B --> D
    C --> E
    D --> E
    E --> F
    F --> G
    G --> H
    H --> I
    I --> J

    style D fill:#aed6f1,color:#000
    style H fill:#d5f5e3,color:#000
    style J fill:#76b900,color:#000
```

### 2.2 Runtime Architecture

```mermaid
flowchart TD
    subgraph Host["Raspberry Pi 5"]
        Kernel["Existing Linux Kernel"]
        Modules["Kernel Modules"]
        BTF["External BTF File"]
        Agent["K3s Agent"]
    end

    subgraph Container["Cilium Agent Container"]
        Mount["Host /lib/modules Mount"]
        Loader["Userspace BPF Loader"]
        Cilium["Cilium Networking"]
    end

    Kernel --> Modules
    BTF --> Mount
    Mount -.->|Optional metadata lookup| Loader
    Agent --> Cilium
    Loader --> Cilium
    Cilium -->|BPF system calls| Kernel

    style Kernel fill:#aed6f1,color:#000
    style BTF fill:#d5f5e3,color:#000
    style Cilium fill:#f9e79f,color:#000
```

The external BTF file is stored in a version-specific
directory accessible through the host module mount.

Whether a particular application reads this file
depends on its BTF discovery implementation.

## 3. Validated Environment

### 3.1 Hardware and Operating System

| Component | Validated Value |
|---|---|
| Hardware | Raspberry Pi 5 |
| CPU | ARM Cortex-A76 |
| CPU cores | 4 |
| Architecture | aarch64 |
| Physical memory | 8 GB |
| Operating system | Raspberry Pi OS Bookworm |
| Debian release | Debian 12 |
| Kernel release | 6.12.109+rpt-rpi-v8 |
| Kernel package | 1:6.12.109-1+rpt1 |
| Page size | 4096 bytes |
| Virtual address width | 39 bits |
| Physical address width | 48 bits |

### 3.2 Build Toolchain

| Tool | Version |
|---|---|
| GCC | 12.2.0 |
| GNU Make | 4.3 |
| pahole | 1.24 |
| GNU Binutils | 2.40 |
| DWARF | Version 4 |

### 3.3 Kubernetes Validation Environment

| Component | Version |
|---|---|
| K3s | v1.36.7+k3s1 |
| Cilium | 1.20.5 |
| Cilium Envoy | 1.39.6 |
| Container runtime | containerd |
| CNI routing | VXLAN |
| Node architecture | ARM64 |

## 4. Directory Contents

| Path | Description |
|---|---|
| `sources/` | Original Raspberry Pi Linux source package |
| `configs/config.original` | Original running kernel configuration |
| `configs/config.btf` | Validated BTF build configuration |
| `artifacts/` | Precompiled external BTF metadata |
| `SHA256SUMS` | Source and artifact checksums |
| `COPYING` | Linux kernel licensing information |
| `LICENSES/` | Original kernel license files |

### 4.1 Source Files

| File | Approximate Size |
|---|---:|
| linux_6.12.109.orig.tar.xz | 142 MB |
| linux_6.12.109-1+rpt1.debian.tar.xz | 2.5 MB |
| linux_6.12.109-1+rpt1.dsc | 20 KB |
| config.original | 244 KB |
| config.btf | 244 KB |
| External BTF | 4.9 MB |

The complete build workspace is excluded from the
repository.

The original source archives and packaging files
are retained to reproduce the kernel source tree.

## 5. Download the Source Package

### 5.1 Install Git and Git LFS

Run on Raspberry Pi OS.

```bash
sudo apt-get update

sudo apt-get install -y \
  git \
  git-lfs \
  ca-certificates
```

Initialize Git LFS.

```bash
git lfs install

git lfs version
```

### 5.2 Clone the Repository

The original Linux source archive is intended to be
distributed through Git LFS.

```bash
mkdir -p "$HOME/Work"

cd "$HOME/Work"

git clone --branch k3s \
  https://gitlab.com/limx59/oai-5gc-pi.git

cd oai-5gc-pi

git lfs pull \
  --include="third_party/raspberrypi-btf/sources/linux_6.12.109.orig.tar.xz"
```

Enter the BTF component directory.

```bash
cd "$HOME/Work/oai-5gc-pi/third_party/raspberrypi-btf"

export BTF_ROOT="$PWD"
```

When using an existing checkout, change into its
third_party/raspberrypi-btf directory and define
BTF_ROOT accordingly.

### 5.3 Verify Source Integrity

```bash
cd "$BTF_ROOT"

sha256sum -c SHA256SUMS
```

Expected results:

```text
sources/linux_6.12.109-1+rpt1.debian.tar.xz: OK
sources/linux_6.12.109-1+rpt1.dsc: OK
sources/linux_6.12.109.orig.tar.xz: OK
configs/config.btf: OK
configs/config.original: OK
artifacts/vmlinux-6.12.109+rpt-rpi-v8.btf: OK
```

Inspect the source archive.

```bash
ls -lh "$BTF_ROOT/sources/"

file "$BTF_ROOT/sources/linux_6.12.109.orig.tar.xz"

xz -t "$BTF_ROOT/sources/linux_6.12.109.orig.tar.xz"
```

If the archive contains only a small Git LFS pointer,
retrieve the corresponding Git LFS object before
attempting to build.

## 6. Check Kernel Compatibility

### 6.1 Inspect the Running Kernel

```bash
uname -a

uname -r

uname -m

getconf PAGESIZE

cat /etc/os-release
```

The precompiled artifact targets:

```text
6.12.109+rpt-rpi-v8
```

### 6.2 Check Native BTF Availability

```bash
if [ -r /sys/kernel/btf/vmlinux ]; then

    echo "Native kernel BTF is available."

    ls -lh /sys/kernel/btf/vmlinux

else

    echo "Native kernel BTF is unavailable."

fi
```

If native BTF is already available and usable by the
target application, external BTF may be unnecessary.

### 6.3 Inspect Kernel Features

```bash
grep -E 'CONFIG_(DEBUG_INFO|BPF|BPF_SYSCALL|BPF_JIT|CGROUP_BPF|MEMCG|ARM64_VA_BITS|ARM64_PA_BITS|ARM64_4K_PAGES)' \
  "/boot/config-$(uname -r)"
```

### 6.4 Compare Kernel Configurations

```bash
cd "$BTF_ROOT"

diff -u \
  configs/config.original \
  "/boot/config-$(uname -r)"
```

An empty diff indicates identical configuration files.

Confirm the matching kernel source, architecture,
package revision and configuration before using
the precompiled metadata.

## 7. Option A - Install Precompiled BTF

This option uses the precompiled BTF artifact included
in this repository.

It avoids the local kernel compilation process.

### 7.1 Install Validation Dependencies

```bash
sudo apt-get update

sudo apt-get install -y \
  pahole \
  binutils
```

### 7.2 Verify the Precompiled Artifact

```bash
(
  set -eu

  cd "$BTF_ROOT"

  kernel=$(uname -r)

  test "$kernel" = "6.12.109+rpt-rpi-v8"

  test "$(uname -m)" = "aarch64"

  test "$(getconf PAGESIZE)" = "4096"

  cmp configs/config.original "/boot/config-$kernel"

  src="artifacts/vmlinux-${kernel}.btf"

  printf '%s  %s\n' \
    '20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4' \
    "$src" |
    sha256sum -c -

  test "$(stat -c %s "$src")" -eq 5056996

  for type in task_struct sk_buff net_device bpf_map; do

      pahole -F btf -C "$type" "$src" >/dev/null

      echo "$type: PASS"

  done

  echo "Precompiled BTF validation: PASS"
)
```

### 7.3 Install the External BTF File

```bash
(
  set -eu

  cd "$BTF_ROOT"

  kernel=$(uname -r)

  test "$kernel" = "6.12.109+rpt-rpi-v8"

  test "$(uname -m)" = "aarch64"

  test "$(getconf PAGESIZE)" = "4096"

  cmp configs/config.original "/boot/config-$kernel"

  src="artifacts/vmlinux-${kernel}.btf"

  dst="/lib/modules/${kernel}/vmlinux-${kernel}"

  printf '%s  %s\n' \
    '20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4' \
    "$src" |
    sha256sum -c -

  test -d "/lib/modules/$kernel"

  if [ -e "$dst" ] || [ -L "$dst" ]; then

      if [ -f "$dst" ] &&
         [ ! -L "$dst" ] &&
         cmp -s "$src" "$dst"
      then

          echo "Matching external BTF is already installed."

          exit 0
      fi

      echo "Existing target requires manual review: $dst"

      exit 1
  fi

  pahole -F btf -C sk_buff "$src" >/dev/null

  sudo install -o root -g root -m 0644 \
    "$src" "$dst"

  cmp "$src" "$dst"

  pahole -F btf -C sk_buff "$dst" >/dev/null

  ls -lh "$dst"

  sha256sum "$dst"

  echo "External BTF installation: PASS"
)
```

### 7.4 Installation Location

The validated external BTF file is installed at:

```text
/lib/modules/6.12.109+rpt-rpi-v8/vmlinux-6.12.109+rpt-rpi-v8
```

The file uses the conventional version-specific
vmlinux lookup location supported by some BPF libraries.

This artifact contains raw BTF data rather than a
complete kernel ELF executable.

No boot image replacement is performed.

The file becomes available immediately to compatible
userspace applications.

Applications that cache kernel metadata may require
a controlled restart or an explicit BTF path.

## 8. Option B - Build BTF from Source

This option reproduces the original compilation
process on Raspberry Pi 5.

The procedure uses the source archives supplied
in this repository.

### 8.1 Resource Requirements

The original build consumed approximately 4.6 GB
of disk space including build intermediates.

Reserve additional space for temporary linker output
and normal operating system activity.

A minimum of 10 GB of free working space is recommended
for this particular build as a planning margin.

Check available resources.

```bash
nproc

free -h

df -h "$HOME"

uname -r
```

### 8.2 Install Build Dependencies

#### 8.2.1 Existing Build Environment

The original Raspberry Pi 5 development environment
already contained the standard Linux kernel build tools.

The following components were available before the
external BTF generation procedure.

| Component | Purpose |
|---|---|
| GCC | Native ARM64 compilation |
| GNU Make | Kernel build automation |
| Binutils | Linking and BTF extraction |
| bc | Kernel build calculations |
| Bison | Parser generation |
| Flex | Lexical analyzer generation |
| OpenSSL development headers | Kernel build dependencies |
| Python 3 | Configuration and validation utilities |
| XZ Utils | Source archive decompression |

Check the existing development environment.

```bash
for tool in gcc make ld objcopy readelf bc bison flex python3 xz; do
    printf '%-16s ' "$tool"
    command -v "$tool" || echo "MISSING"
done
```

Developers using a fresh Debian installation may need
to install additional standard build dependencies.

The following command is provided for fresh development
environments.

```bash
sudo apt update

sudo apt install --no-remove \
  build-essential \
  bc \
  bison \
  flex \
  libssl-dev \
  binutils \
  xz-utils \
  python3
```

#### 8.2.2 BTF Build Dependencies

The original deployment used the following command
on Raspberry Pi OS based on Debian 12 Bookworm.

```bash
sudo apt install --no-remove pahole libelf-dev dpkg-dev
```

The original APT installation history recorded the
following package changes on December 12, 2026.

| Package | Version | Original installation status |
|---|---|---|
| pahole | 1.24-4.1 | Newly installed |
| libelf-dev | 0.188-2.1 | Newly installed |
| dpkg-dev | Existing package | Already installed |

The deployment successfully generated external BTF
without explicitly installing either the `dwarves`
package or the `libdw-dev` development package.

The `pahole` executable was provided by the Debian
`pahole` package.

The exact package requirements may vary across
distributions and kernel configurations.

#### 8.2.3 Automated Dependency Verification

The repository provides an automated dependency checker.

Source file: [install-dependencies.sh](scripts/install-dependencies.sh)

Run the following commands from the component directory.

```bash
./scripts/install-dependencies.sh --check
```

The default mode performs read-only checks.

```bash
./scripts/install-dependencies.sh
```

Install missing BTF-specific dependencies when required.

```bash
./scripts/install-dependencies.sh --install
```

The installation mode only manages the following packages.

- pahole
- libelf-dev
- dpkg-dev

Standard development tools are checked separately.

Git LFS is used during source retrieval and is not a
kernel compilation dependency.

#### 8.2.4 Verify Installed Tools

```bash
gcc --version | head -n 1

make --version | head -n 1

pahole --version

objcopy --version | head -n 1

dpkg-source --version | head -n 1
```

Verify the installed package versions.

```bash
dpkg-query -W \
  -f='${Package}\t${Version}\n' \
  pahole libelf-dev dpkg-dev
```

Expected pahole version from the original environment.

```text
v1.24
```

### 8.3 Prepare an Independent Build Directory

Keep build intermediates outside the source repository.

Run the following commands in the same Bash session.

```bash
export BTF_BUILD="$HOME/Work/rpi-btf-build-6.12.109"

mkdir -p "$BTF_BUILD"

echo "BTF source: $BTF_ROOT"

echo "Build directory: $BTF_BUILD"
```

Verify the original files before extraction.

```bash
(
  set -eu

  cd "$BTF_ROOT"

  sha256sum -c SHA256SUMS

  test "$(uname -r)" = "6.12.109+rpt-rpi-v8"

  test "$(uname -m)" = "aarch64"

  cmp configs/config.original "/boot/config-$(uname -r)"
)
```

### 8.4 Extract the Raspberry Pi Kernel Sources

The Debian source package contains the original Linux
source archive and Raspberry Pi-specific packaging
and patch files.

```bash
(
  set -eu

  : "${BTF_ROOT:?BTF_ROOT is required}"

  : "${BTF_BUILD:?BTF_BUILD is required}"

  cd "$BTF_BUILD"

  if [ -e linux-6.12.109 ]; then
      echo "Existing build directory detected."
      exit 1
  fi

  nice -n 15 ionice -c 3 \
    dpkg-source -x \
    "$BTF_ROOT/sources/linux_6.12.109-1+rpt1.dsc" \
    linux-6.12.109
)
```

Verify source extraction.

```bash
cd "$BTF_BUILD/linux-6.12.109"

ls -lh Makefile

ls -lh scripts/config

ls -lh COPYING

ls -lh debian/patches/series

tail -n 10 debian/patches/series
```

The original build applied the Raspberry Pi kernel
patch through the Debian source extraction process.

The historical source package signature could not
be independently verified during the original build.

Review the source provenance in Section 16 before
compiling distributed third-party source code.

### 8.5 Prepare the Original Kernel Configuration

```bash
cd "$BTF_BUILD/linux-6.12.109"

cp "$BTF_ROOT/configs/config.original" .config

cp .config .config.original
```

Check the original configuration.

```bash
grep -E 'CONFIG_(DEBUG_INFO|BPF_SYSCALL|ARM64_4K_PAGES|MEMCG)' \
  .config
```

### 8.6 Enable DWARF and BTF Generation

```bash
cd "$BTF_BUILD/linux-6.12.109"

./scripts/config \
  --disable DEBUG_INFO_NONE \
  --enable DEBUG_INFO_DWARF4 \
  --disable DEBUG_INFO_REDUCED \
  --disable DEBUG_INFO_SPLIT \
  --enable DEBUG_INFO_BTF

make olddefconfig
```

Validate the generated configuration.

```bash
grep -E 'CONFIG_(DEBUG_INFO|PAHOLE_VERSION|ARM64_4K_PAGES)' \
  .config

./scripts/diffconfig .config.original .config
```

Expected configuration:

```text
CONFIG_PAHOLE_VERSION=124
CONFIG_ARM64_4K_PAGES=y
CONFIG_DEBUG_INFO=y
CONFIG_DEBUG_INFO_DWARF4=y
CONFIG_DEBUG_INFO_BTF=y
CONFIG_DEBUG_INFO_BTF_MODULES=y
```

Verify the required options.

```bash
(
  set -eu

  grep -qx 'CONFIG_DEBUG_INFO=y' .config

  grep -qx 'CONFIG_DEBUG_INFO_DWARF4=y' .config

  grep -qx 'CONFIG_DEBUG_INFO_BTF=y' .config

  grep -qx 'CONFIG_ARM64_4K_PAGES=y' .config

  echo "BTF configuration: PASS"
)
```

### 8.7 Compare with the Validated Build Configuration

The original BTF-enabled configuration is included
in the repository.

```bash
cd "$BTF_BUILD/linux-6.12.109"

./scripts/diffconfig \
  "$BTF_ROOT/configs/config.btf" \
  .config
```

Review differences before continuing.

Compiler version strings and build-tool-dependent
options may vary across installations.

### 8.8 Compile vmlinux

The original Raspberry Pi was running other workloads
during compilation.

A single parallel job was selected to reduce memory
pressure and CPU contention.

```bash
cd "$BTF_BUILD/linux-6.12.109"

nohup nice -n 15 ionice -c 3 \
  make -j1 vmlinux \
  > "$BTF_BUILD/btf-build.log" 2>&1 </dev/null &

echo "$!" > "$BTF_BUILD/btf-build.pid"

echo "Build PID: $!"
```

The compilation runs in the background.

The build target produces a kernel ELF file with
debugging and BTF information.

The running kernel remains unchanged.

### 8.9 Monitor the Compilation Process

```bash
cd "$BTF_BUILD"

watch -n 30 '
  echo "=== Build Process ==="

  ps -p "$(cat btf-build.pid)" \
    -o pid,etime,stat,cmd

  echo "=== Build Progress ==="

  tail -n 10 btf-build.log

  echo "=== Disk Space ==="

  df -h .

  echo "=== Memory ==="

  free -h

  if command -v vcgencmd >/dev/null; then

      echo "=== CPU Temperature ==="

      vcgencmd measure_temp

      echo "=== Throttling ==="

      vcgencmd get_throttled

  fi
'
```

Press Ctrl+C to exit the monitoring command.

The background build continues independently.

### 8.10 Verify Compilation Completion

After the build process has exited, inspect the
generated files and the final build log.

```bash
cd "$BTF_BUILD/linux-6.12.109"

tail -n 20 "$BTF_BUILD/btf-build.log"

ls -lh vmlinux System.map

readelf -SW vmlinux | grep '\.BTF'
```

The original successful build ended with:

```text
LD      vmlinux
BTFIDS  vmlinux
NM      System.map
SORTTAB vmlinux
```

Verify the ELF file and BTF section.

```bash
(
  set -eu

  cd "$BTF_BUILD/linux-6.12.109"

  test -s vmlinux

  test -s System.map

  readelf -SW vmlinux |
    grep -E '[[:space:]]\.BTF[[:space:]]'

  echo "BTF section detected."
)
```

The original compilation generated:

| File | Approximate Size |
|---|---:|
| vmlinux | 362 MB |
| System.map | 4.2 MB |
| Complete workspace | 4.6 GB |

### 8.11 Extract the BTF Section

Extract the raw BTF section using GNU objcopy.

```bash
(
  set -eu

  cd "$BTF_BUILD/linux-6.12.109"

  btf="$BTF_BUILD/vmlinux-$(uname -r).btf"

  if [ -e "$btf" ]; then
      echo "Output already exists: $btf"
      exit 1
  fi

  objcopy -O binary \
    --only-section=.BTF \
    vmlinux "$btf"

  test -s "$btf"

  echo "=== Extracted BTF ==="

  ls -lh "$btf"

  stat -c '%n %s bytes' "$btf"

  echo "=== BTF Header ==="

  od -An -tx1 -N24 "$btf"

  echo "=== SHA256 ==="

  sha256sum "$btf"
)
```

The original extracted BTF header was:

```text
9f eb 01 00 18 00 00 00 00 00 00 00 58 c4 2c 00
58 c4 2c 00 74 65 20 00
```

### 8.12 Validate the Newly Compiled BTF

```bash
(
  set -eu

  btf="$BTF_BUILD/vmlinux-$(uname -r).btf"

  for type in task_struct sk_buff net_device bpf_map; do

      echo "========== $type =========="

      pahole -F btf -C "$type" "$btf" >/dev/null

      echo "$type: PASS"

  done

  echo "BTF parsing validation: PASS"
)
```

Inspect a kernel data structure.

```bash
btf="$BTF_BUILD/vmlinux-$(uname -r).btf"

pahole -F btf -C sk_buff "$btf" |
  head -n 30
```

### 8.13 Compare with the Precompiled Artifact

```bash
kernel=$(uname -r)

sha256sum \
  "$BTF_BUILD/vmlinux-${kernel}.btf" \
  "$BTF_ROOT/artifacts/vmlinux-${kernel}.btf"
```

Compare both files.

```bash
kernel=$(uname -r)

if cmp -s \
  "$BTF_BUILD/vmlinux-${kernel}.btf" \
  "$BTF_ROOT/artifacts/vmlinux-${kernel}.btf"
then
    echo "Binary comparison: IDENTICAL"
else
    echo "Binary comparison: DIFFERENT"
    echo "Review source and configuration differences."
fi
```

Differences in toolchain versions and build configuration
can affect generated BTF metadata.

A successful type parsing test alone does not establish
complete kernel type-layout compatibility.

### 8.14 Install the Newly Compiled BTF

Run this step only after reviewing the build configuration
and validation results.

```bash
(
  set -eu

  kernel=$(uname -r)

  test "$kernel" = "6.12.109+rpt-rpi-v8"

  test "$(uname -m)" = "aarch64"

  cmp "$BTF_ROOT/configs/config.original" \
    "/boot/config-$kernel"

  src="$BTF_BUILD/vmlinux-${kernel}.btf"

  dst="/lib/modules/${kernel}/vmlinux-${kernel}"

  test -s "$src"

  test -d "/lib/modules/$kernel"

  for type in task_struct sk_buff net_device bpf_map; do
      pahole -F btf -C "$type" "$src" >/dev/null
  done

  if [ -e "$dst" ] || [ -L "$dst" ]; then

      if [ -f "$dst" ] &&
         [ ! -L "$dst" ] &&
         cmp -s "$src" "$dst"
      then
          echo "Matching BTF already installed."
          exit 0
      fi

      echo "Existing BTF requires manual review."
      exit 1
  fi

  sudo install -o root -g root -m 0644 \
    "$src" "$dst"

  cmp "$src" "$dst"

  sha256sum "$dst"

  echo "External BTF installation: PASS"
)
```

The procedure deliberately avoids installing the
newly compiled kernel and kernel modules.

Do not execute kernel replacement commands as part
of this external BTF workflow.

## 9. Verify the BTF Artifact

### 9.1 Verify Installation

```bash
kernel=$(uname -r)

btf="/lib/modules/${kernel}/vmlinux-${kernel}"

ls -lh "$btf"

stat -c '%n %U %G %a %s bytes' "$btf"

sha256sum "$btf"
```

### 9.2 Verify Kernel Types

```bash
(
  set -eu

  kernel=$(uname -r)

  btf="/lib/modules/${kernel}/vmlinux-${kernel}"

  test -r "$btf"

  for type in task_struct sk_buff net_device bpf_map; do

      pahole -F btf -C "$type" "$btf" >/dev/null

      echo "$type: PASS"

  done

  echo "External BTF verification: PASS"
)
```

### 9.3 Inspect BTF Using bpftool

If a compatible bpftool package is available:

```bash
sudo apt-get install -y bpftool
```

Inspect the external BTF file directly.

```bash
kernel=$(uname -r)

btf="/lib/modules/${kernel}/vmlinux-${kernel}"

bpftool btf dump file "$btf" format raw |
  head -n 30
```

Generate a C header from the BTF metadata.

```bash
kernel=$(uname -r)

btf="/lib/modules/${kernel}/vmlinux-${kernel}"

mkdir -p "$HOME/Work/rpi-btf-headers"

bpftool btf dump file "$btf" format c \
  > "$HOME/Work/rpi-btf-headers/vmlinux.h"

ls -lh "$HOME/Work/rpi-btf-headers/vmlinux.h"
```

The original deployment used pahole for type parsing.
The bpftool commands are additional verification options.

## 10. Cilium Integration

### 10.1 Host File Visibility

The validated Cilium DaemonSet mounts the host
kernel module directory.

Inspect the volume configuration from a Kubernetes
management machine.

```bash
kubectl -n kube-system get ds cilium \
  -o yaml |
  grep -A 5 -B 3 '/lib/modules'
```

The expected host path is:

```text
/lib/modules
```

### 10.2 Verify Cilium Agent Status

```bash
kubectl get node rpi5 -o wide

kubectl -n kube-system get pods \
  --field-selector spec.nodeName=rpi5 \
  -o wide
```

Identify the Cilium Pod.

```bash
pod=$(kubectl -n kube-system get pods \
  -l k8s-app=cilium \
  --field-selector spec.nodeName=rpi5 \
  -o jsonpath='{.items[0].metadata.name}')

echo "$pod"
```

Inspect Cilium operational status.

```bash
kubectl -n kube-system exec \
  "$pod" -c cilium-agent -- \
  cilium-dbg status
```

Inspect BTF-related startup messages.

```bash
kubectl -n kube-system logs \
  "$pod" -c cilium-agent |
  grep -Ei 'btf|vmlinux' || true
```

Absence of BTF-related log messages does not
prove whether external metadata was loaded.

### 10.3 Validated Cilium Results

The Raspberry Pi Cilium agent reported the following
status during the original deployment.

```text
Kubernetes: Ok
Cilium: Ok
Cilium health daemon: Ok
KubeProxyReplacement: False
Routing: Network: Tunnel [vxlan]
Attach Mode: TCX
Device Mode: veth
Controller Status: 18/18 healthy
Cluster health: 6/6 reachable
```

### 10.4 Separate Envoy Compatibility Requirement

The Raspberry Pi kernel uses a 39-bit virtual
address space.

The original Cilium Envoy image encountered a
TCMalloc address allocation failure.

That problem was resolved separately through an
ARM64-compatible Envoy deployment.

BTF generation does not resolve the Envoy allocator
compatibility issue.

Refer to the [K3s infrastructure documentation](../../k3s/README.md)
for the complete Cilium Envoy adaptation procedure.

## 11. Reboot and Persistence

### 11.1 External BTF Persistence

The installed BTF artifact is a regular filesystem
object stored under the kernel module directory.

It persists across reboots while the matching
kernel directory remains present.

The file does not require a dedicated systemd
service or a permanent bind mount.

Compatible userspace applications must discover
or explicitly open the file.

### 11.2 Post-Reboot Verification

After rebooting the Raspberry Pi, verify the
running kernel and installed metadata.

```bash
(
  set -eu

  kernel=$(uname -r)

  btf="/lib/modules/${kernel}/vmlinux-${kernel}"

  echo "Running kernel: $kernel"

  test -r "$btf"

  ls -lh "$btf"

  sha256sum "$btf"

  pahole -F btf -C sk_buff "$btf" >/dev/null

  echo "External BTF persistence: PASS"
)
```

### 11.3 Kubernetes Service Verification

For Raspberry Pi systems participating in K3s:

```bash
systemctl is-enabled k3s-agent

systemctl is-active k3s-agent

sudo journalctl -u k3s-agent \
  -n 30 --no-pager
```

If the Raspberry Pi also provides WireGuard routing,
coordinate reboot operations with the availability
requirements of the cluster.

## 12. Kernel Upgrade

The external BTF artifact is tied to a particular
kernel build.

Inspect the kernel after an upgrade.

```bash
uname -r

uname -m

getconf PAGESIZE

ls -lh "/lib/modules/$(uname -r)/"

ls -lh /sys/kernel/btf/vmlinux 2>/dev/null || true
```

If the new kernel provides native BTF, evaluate
native support first.

Otherwise:

1. Obtain matching authenticated kernel sources.
2. Obtain the matching Debian and Raspberry Pi patches.
3. Preserve the new kernel configuration.
4. Enable debugging and BTF generation for the build.
5. Build the corresponding vmlinux ELF file.
6. Extract and validate the external BTF section.
7. Install it under the new kernel-specific directory.
8. Repeat Kubernetes and eBPF workload validation.

Do not rename an old BTF artifact to match a newer
kernel version.

## 13. Troubleshooting

### 13.1 Native Kernel BTF Is Missing

```bash
grep -E 'CONFIG_DEBUG_INFO|CONFIG_DEBUG_INFO_BTF' \
  "/boot/config-$(uname -r)"
```

If debugging information is disabled, determine
whether the target application supports external BTF.

### 13.2 BTF Build Option Is Missing

```bash
pahole --version

gcc --version

grep -E 'CONFIG_(PAHOLE|DEBUG_INFO|BPF_SYSCALL)' \
  "$BTF_BUILD/linux-6.12.109/.config"
```

Review kernel configuration dependencies and
the installed build toolchain.

### 13.3 Compilation Failure

```bash
tail -n 60 "$BTF_BUILD/btf-build.log"

grep -inE 'error:|fatal error|failed|killed' \
  "$BTF_BUILD/btf-build.log" |
  tail -n 30

free -h

df -h "$BTF_BUILD"
```

Inspect kernel memory pressure and out-of-memory events.

```bash
sudo journalctl -k -b |
  grep -Ei 'out of memory|oom-kill|killed process' |
  tail -n 30
```

### 13.4 Missing BTF Section

```bash
cd "$BTF_BUILD/linux-6.12.109"

readelf -SW vmlinux |
  grep -E '\.BTF|\.debug_info'

grep -E '^CONFIG_DEBUG_INFO_BTF=' .config
```

Verify that kernel linking and BTF generation completed
successfully.

### 13.5 Invalid External BTF

```bash
kernel=$(uname -r)

btf="/lib/modules/${kernel}/vmlinux-${kernel}"

stat "$btf"

od -An -tx1 -N24 "$btf"

pahole -F btf -C task_struct "$btf"
```

Confirm the artifact is raw BTF data extracted from
the matching kernel build.

### 13.6 Source Archive Is a Git LFS Pointer

```bash
cd "$BTF_ROOT"

git lfs ls-files

git lfs pull

ls -lh sources/

sha256sum -c SHA256SUMS
```

## 14. Uninstallation

Before removing external BTF metadata, identify any
applications that depend on it.

The following procedure applies only to the original
precompiled artifact with the recorded SHA256 digest.

It moves the artifact into a backup directory so that
the operation can be reversed.

```bash
(
  set -eu

  kernel=$(uname -r)

  test "$kernel" = "6.12.109+rpt-rpi-v8"

  btf="/lib/modules/${kernel}/vmlinux-${kernel}"

  test -f "$btf"

  test ! -L "$btf"

  expected="20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4"

  actual=$(sha256sum "$btf" | awk '{print $1}')

  test "$actual" = "$expected"

  backup=$(sudo mktemp -d /var/backups/rpi-btf.XXXXXX)

  sudo mv "$btf" "$backup/"

  echo "External BTF moved to: $backup"
)
```

Reinstall the artifact using Section 7 if required.

The removal procedure does not replace the boot
kernel or uninstall kernel modules.

## 15. Validation Results

### 15.1 Build Results

Validation date: December 12, 2026.

| Item | Recorded Result |
|---|---|
| Build platform | Raspberry Pi 5 ARM64 |
| Kernel version | 6.12.109+rpt-rpi-v8 |
| Parallel jobs | 1 |
| CPU scheduling priority | nice 15 |
| I/O scheduling class | Idle |
| Build duration | Approximately 70 minutes |
| Build workspace | Approximately 4.6 GB |
| vmlinux | 362 MB |
| System.map | 4.2 MB |
| External BTF | 5,056,996 bytes |
| BTF section extraction | PASS |
| BTF checksum verification | PASS |
| BTF parsing | PASS |
| Reboot file persistence | PASS |

### 15.2 Type Parsing Results

```text
task_struct: PASS
sk_buff: PASS
net_device: PASS
bpf_map: PASS
```

### 15.3 Kubernetes Integration Results

| Test | Result |
|---|---|
| Raspberry Pi Kubernetes registration | PASS |
| Raspberry Pi Node Ready | PASS |
| Cilium agent | PASS |
| ARM64 container scheduling | PASS |
| Cluster reachability | 6/6 |
| Cross-architecture HTTP requests | 50/50 |
| Cross-architecture file integrity | 10/10 |
| Internal DNS | PASS |
| External DNS | PASS |
| Direct tracing of external BTF consumption | Not performed |

The recorded results establish the operational status
of the complete experimental configuration.

They do not isolate the contribution of external BTF
from other kernel and Cilium configuration changes.

### 15.4 Original Artifact SHA256

```text
20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4
```

## 16. Source Provenance and Licensing

### 16.1 Original Source Repository

The Linux source package used in this experiment
originated from the Raspberry Pi Debian package archive.

- [Raspberry Pi Linux Package Archive](https://archive.raspberrypi.com/debian/pool/main/l/linux/)
- [Raspberry Pi Linux Kernel Repository](https://github.com/raspberrypi/linux)

Original package version:

```text
1:6.12.109-1+rpt1
```

The original package files are retained in the
sources directory.

### 16.2 Archived File Checksums

```text
f76fe2eb4713ded76eb40d4061de21ddd65392648562f63db71a5773cede80a8  sources/linux_6.12.109-1+rpt1.debian.tar.xz
cc0616a77e8bcedc5d509d65f91f508e05c4a2c3f02fbb04da152cacc42511bf  sources/linux_6.12.109-1+rpt1.dsc
5484e552a334e15019f4aeba89e5b58f04651cf2f4e24e04de9f152f1c38e3fa  sources/linux_6.12.109.orig.tar.xz
a6f175842954e8d04ae9d332087627d0da4a8616b26177233616baa0d48c00b6  configs/config.btf
9bde5043de986d56373891512fb2b0175b623f0822bc07a399f5ef28d90e66c6  configs/config.original
20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4  artifacts/vmlinux-6.12.109+rpt-rpi-v8.btf
```

The checksums identify the files archived by this project.

The original historical DSC signature could not be
verified because the required maintainer public key
was unavailable during the experiment.

Archived checksums provide integrity comparison against
the recorded files. They do not independently authenticate
the original publisher.

### 16.3 Licensing

The original Linux kernel source package and its
associated license files are preserved in this directory.

The kernel COPYING file identifies:

```text
SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note
```

Refer to the original licensing information:

- [COPYING](COPYING)
- [GPL-2.0](LICENSES/preferred/GPL-2.0)
- [Linux syscall exception](LICENSES/exceptions/Linux-syscall-note)

Individual source files and Debian packaging components
may contain additional licensing notices.

The original third-party copyrights and licensing
notices remain applicable.

## 17. References

- [Linux Kernel BTF Documentation](https://docs.kernel.org/bpf/btf.html)
- [Linux Kernel BPF Documentation](https://docs.kernel.org/bpf/)
- [Linux Kernel Build System](https://docs.kernel.org/kbuild/)
- [Raspberry Pi Documentation](https://www.raspberrypi.com/documentation/)
- [Raspberry Pi Linux Kernel](https://github.com/raspberrypi/linux)
- [Dwarves and pahole](https://github.com/acmel/dwarves)
- [libbpf](https://github.com/libbpf/libbpf)
- [Cilium](https://github.com/cilium/cilium)
- [Cilium Documentation](https://docs.cilium.io/)
- [K3s Documentation](https://docs.k3s.io/)
- [OAI-Pi K3s Deployment Guide](../../k3s/README.md)
