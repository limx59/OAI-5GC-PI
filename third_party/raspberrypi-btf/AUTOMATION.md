# Raspberry Pi 5 External BTF Automation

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

### Git LFS Preflight

Before compiling the kernel, verify that the complete
Linux source archive is available.

From the repository root, retrieve any missing objects.

```bash
git lfs install

git lfs pull
```

If Git LFS is missing on Debian or Ubuntu, install it first.

```bash
sudo apt-get update

sudo apt-get install -y git-lfs
```

Run the automated source and dependency checks from
the BTF component directory.

```bash
./scripts/build-btf.sh --check
```

The build script detects incomplete Git LFS checkouts
before source extraction.

Developers using the precompiled BTF artifact can
skip the kernel source download and use the
artifact-specific verification procedure.

```bash
./scripts/verify-btf.sh

./scripts/install-btf.sh --check
```

The complete source checksum manifest requires all
source archives to be present.

See the [Git LFS troubleshooting guide](README.md#git-lfs-requirements-and-troubleshooting)
for additional recovery procedures.

## 1. Overview

This guide describes the automated generation, extraction,
validation and installation of external BPF Type Format
(BTF) data for the Raspberry Pi 5.

The implementation reproduces the original OAI-Pi
experimental procedure.

The complete kernel source archives, Debian packaging
files, kernel configurations and reference BTF artifact
are distributed with this component.

See the [main documentation](README.md) for the original
manual procedure, architecture and source provenance.

## 2. Supported Environment

| Component | Reference configuration |
|---|---|
| Hardware | Raspberry Pi 5 |
| Architecture | ARM64 |
| Operating system | Debian 12 Bookworm |
| Kernel | 6.12.109+rpt-rpi-v8 |
| Kernel source | 6.12.109-1+rpt1 |
| Page size | 4096 bytes |
| Virtual address bits | 39 |
| GCC | 12.2.0 |
| GNU Make | 4.3 |
| GNU Binutils | 2.40 |
| pahole | 1.24 |
| BTF size | 5,056,996 bytes |
| Reference build duration | Approximately 70 minutes |

The scripts target this specific kernel build.

A different kernel release, configuration or compiler
environment may require a new reference artifact.

## 3. Architecture

```mermaid
flowchart TD
    A[Kernel Compatibility Check] --> B{Artifact Source}
    B -->|Source| C[Debian Kernel Sources]
    C --> D[Kernel Configuration]
    D --> E[Build vmlinux]
    E --> F[Extract BTF]
    B -->|Precompiled| G[Reference BTF]
    G --> H[Verify SHA256 and Types]
    F --> H
    H --> I[Install External BTF]
    I --> J[Verify Installed Artifact]
    J --> K[Validate Cilium]
```

## 4. Automation Scripts

| Script | Purpose |
|---|---|
| [install-dependencies.sh](scripts/install-dependencies.sh) | Check and install dependencies |
| [build-btf.sh](scripts/build-btf.sh) | Configure and compile vmlinux |
| [extract-btf.sh](scripts/extract-btf.sh) | Extract the raw BTF section |
| [verify-btf.sh](scripts/verify-btf.sh) | Verify BTF integrity and parsing |
| [install-btf.sh](scripts/install-btf.sh) | Install external BTF |

## 5. Download the Repository

Install Git LFS.

```bash
sudo apt-get update

sudo apt-get install -y git git-lfs

git lfs install
```

Clone the K3s development branch.

```bash
git clone --branch k3s \
  https://gitlab.com/limx59/oai-5gc-pi.git

cd oai-5gc-pi

git lfs pull

cd third_party/raspberrypi-btf

export BTF_ROOT="$PWD"
```

Verify the source archives and reference artifact.

```bash
cd "$BTF_ROOT"

sha256sum -c SHA256SUMS
```

All six archived files should pass verification.

Checksums verify consistency with the distributed
files. Review the source provenance and historical
signature limitations in the main README before building.

### 5.1 Kernel Source Archives

The complete kernel source package is provided under
the `sources/` directory.

The package consists of three files.

```text
sources/
├── linux_6.12.109.orig.tar.xz
├── linux_6.12.109-1+rpt1.debian.tar.xz
└── linux_6.12.109-1+rpt1.dsc
```

The original source archive is retrieved through Git LFS.

Verify the downloaded archives.

```bash
cd "$BTF_ROOT"

ls -lh sources/

file sources/linux_6.12.109.orig.tar.xz

sha256sum -c SHA256SUMS
```

### 5.2 Automatic Source Extraction

The [build script](scripts/build-btf.sh) includes
the Debian source extraction operation.

The following excerpt documents the internal implementation.

```bash
nice -n 15 ionice -c 3 \
    dpkg-source -x \
    "$DSC" \
    "linux-$KERNEL_VERSION"
```

The variables in this excerpt are initialized by
the build script.

Developers using the automated build workflow can
proceed directly to the dependency checks and build
instructions in Section 8.

### 5.3 Optional Manual Source Extraction

For independent source inspection and kernel development,
extract the complete source package into a separate
development directory.

```bash
sudo apt install --no-remove dpkg-dev xz-utils
```

```bash
(
  set -eu

  : "${BTF_ROOT:?Set BTF_ROOT first}"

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
  test -s kernel/bpf/btf.c

  echo "Source extraction: PASS"

  pwd
  du -sh .
)
```

### 5.4 Inspect Raspberry Pi Kernel Patches

```bash
cd "$HOME/Work/rpi-linux-source-6.12.109/linux-6.12.109"

ls -lh debian/patches/

cat debian/patches/series

ls -lh kernel/bpf/btf.c
```

The manually extracted directory is intended for
source inspection and independent development.

The automated build creates its own clean source tree
to preserve the reference build procedure.

The original source archives remain unchanged.

## 6. Check Kernel Compatibility

```bash
uname -r

uname -m

getconf PAGESIZE

grep -E '^CONFIG_(ARM64_VA_BITS|ARM64_4K_PAGES)' \
  "/boot/config-$(uname -r)"
```

Expected kernel release:

```text
6.12.109+rpt-rpi-v8
```

Check native BTF availability.

```bash
if [ -r /sys/kernel/btf/vmlinux ]; then
    echo "Native kernel BTF is available."
else
    echo "Native kernel BTF is unavailable."
fi
```

If native BTF is available, evaluate whether an
external artifact is required.

## 7. Option A — Install Precompiled BTF

This method avoids kernel compilation.

Install the BTF parsing utility.

```bash
sudo apt install --no-remove pahole
```

Verify the archived artifact.

```bash
cd "$BTF_ROOT"

./scripts/verify-btf.sh
```

Check installation prerequisites.

```bash
./scripts/install-btf.sh --check
```

Install the reference artifact.

```bash
./scripts/install-btf.sh --install
```

Check the installed file.

```bash
ls -lh "/lib/modules/$(uname -r)/vmlinux-$(uname -r)"
```

Verify installed BTF data.

```bash
./scripts/verify-btf.sh --installed
```

Existing identical files are preserved.

Existing files with different contents cause the
installation to stop.

## 8. Option B — Build BTF from Source

### 8.1 Install Build Dependencies

The original installation command was:

```bash
sudo apt install --no-remove pahole libelf-dev dpkg-dev
```

Standard kernel compilation tools must already be
available. See Section 8.2 of the main README for
fresh development environments.

Check dependencies.

```bash
cd "$BTF_ROOT"

./scripts/install-dependencies.sh --check
```

Install missing BTF-specific packages.

```bash
./scripts/install-dependencies.sh --install
```

### 8.2 Check the Build Environment

```bash
./scripts/build-btf.sh --check
```

The check validates the architecture, running kernel,
source archive checksums and reference configuration.

Allow approximately 10 GB of free working space as
a planning margin for this build.

### 8.3 Start Compilation

```bash
./scripts/build-btf.sh --build
```

The build script creates an independent workspace.

```text
~/Work/rpi-btf-build-6.12.109/
```

The script preserves the original compilation command.

```bash
nohup nice -n 15 ionice -c 3 \
  make -j1 vmlinux \
  > ../btf-build.log 2>&1 </dev/null &
```

This command is shown for reference. Do not execute
it again while the automated build is running.

| Parameter | Purpose |
|---|---|
| nohup | Continue after SSH disconnection |
| nice -n 15 | Reduce CPU scheduling priority |
| ionice -c 3 | Request idle I/O priority |
| make -j1 | Compile with one parallel job |
| vmlinux | Generate the kernel ELF file |

The build script stops if the generated configuration
differs from the archived reference configuration.

### 8.4 Monitor Compilation

```bash
export BTF_BUILD="$HOME/Work/rpi-btf-build-6.12.109"

cd "$BTF_BUILD"

watch -n 30 '
  echo "=== Build Process ==="
  ps -p "$(cat btf-build.pid)" -o pid,etime,stat,cmd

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

Press Ctrl+C to exit the monitor.

### 8.5 Verify Build Completion

Wait until the compilation process has finished.

Review the build log for errors before extracting BTF.

```bash
cd "$BTF_BUILD/linux-6.12.109"

tail -n 20 ../btf-build.log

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

### 8.6 Extract External BTF

```bash
cd "$BTF_ROOT"

./scripts/extract-btf.sh
```

The original extraction operation is:

```bash
objcopy -O binary \
  --only-section=.BTF \
  vmlinux "$btf"
```

The automated script extracts into a temporary file
and publishes the result after validation.

Expected output path:

```text
~/Work/rpi-btf-build-6.12.109/vmlinux-6.12.109+rpt-rpi-v8.btf
```

### 8.7 Verify Generated BTF

```bash
cd "$BTF_ROOT"

./scripts/verify-btf.sh --built
```

The verification checks the reference file size,
magic bytes, SHA256 digest and kernel data structures.

A rebuilt artifact must match the archived reference
digest to pass this strict verification.

A checksum mismatch requires investigation before
installation. Differences in build tools and source
configuration can affect BTF output.

### 8.8 Install Generated BTF

```bash
./scripts/install-btf.sh --check --built

./scripts/install-btf.sh --install --built
```

## 9. BTF Parsing Validation

The original experiment validated four kernel structures.

| Structure | Description |
|---|---|
| task_struct | Kernel task information |
| sk_buff | Network packet buffer |
| net_device | Network interface |
| bpf_map | BPF map metadata |

Run the automated test.

```bash
cd "$BTF_ROOT"

./scripts/verify-btf.sh --installed
```

Manual validation is also supported.

```bash
(
  set -eu

  kernel=$(uname -r)

  btf="/lib/modules/${kernel}/vmlinux-${kernel}"

  for type in task_struct sk_buff net_device bpf_map; do
      echo "========== $type =========="
      pahole -F btf -C "$type" "$btf" |
          grep -E "^struct ${type}[[:space:]]*\{"
  done
)
```

## 10. Installation Verification

Check the file metadata.

```bash
kernel=$(uname -r)

btf="/lib/modules/${kernel}/vmlinux-${kernel}"

ls -lh "$btf"

stat -c '%n %U %G %a %s' "$btf"

sha256sum "$btf"
```

Expected properties:

| Property | Value |
|---|---|
| Owner | root |
| Group | root |
| Permissions | 0644 |
| Size | 5,056,996 bytes |

Expected SHA256:

```text
20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4
```

## 11. Cilium Integration

The OAI-Pi deployment uses the existing host
`/lib/modules` mount inside the Cilium agent.

Check the Raspberry Pi node.

```bash
kubectl get node rpi5 -o wide
```

Check Cilium workloads.

```bash
kubectl -n kube-system get pods \
  --field-selector spec.nodeName=rpi5 \
  -o wide
```

Check the Cilium agent.

```bash
(
  set -eu

  pod=$(kubectl -n kube-system get pods \
    -l k8s-app=cilium \
    --field-selector spec.nodeName=rpi5 \
    -o jsonpath='{.items[0].metadata.name}')

  kubectl -n kube-system exec "$pod" \
    -c cilium-agent -- \
    cilium-dbg status
)
```

Successful BTF parsing establishes that the external
file is readable. Cilium health and logs must be
evaluated separately to establish runtime behavior.

External BTF installation does not create native
kernel BTF under `/sys/kernel/btf/vmlinux`.

## 12. Reboot Persistence

The external artifact is stored on the persistent
filesystem under the kernel-specific module directory.

No additional boot-time copy operation is required
while the kernel release and installed file remain unchanged.

After reboot, verify the installation.

```bash
cd "$BTF_ROOT"

./scripts/verify-btf.sh --installed

systemctl is-active k3s-agent

kubectl get nodes
```

## 13. Kernel Upgrade Considerations

After a kernel upgrade, check the running release.

```bash
uname -r

ls -lh /sys/kernel/btf/vmlinux 2>/dev/null || true

ls -lh "/lib/modules/$(uname -r)/"
```

Avoid reusing an external BTF artifact from another
kernel release.

Obtain the matching kernel source and configuration,
rebuild the artifact and validate compatibility.

## 14. Safety and Scope

The automation preserves existing system files.

The build procedure does not perform the following
operations.

- Install a replacement kernel.
- Install new kernel modules.
- Modify bootloader settings.
- Restart K3s or Cilium.
- Reboot the Raspberry Pi.

The installation script requires elevated privileges
only for writing the external artifact into the
system module directory.

## 15. Related Documentation

- [Raspberry Pi BTF documentation](README.md)
- [OAI-Pi K3s infrastructure](../../k3s/README.md)
- [Kernel licensing information](COPYING)
