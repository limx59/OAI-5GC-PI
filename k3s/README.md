# OAI-Pi Heterogeneous K3s Infrastructure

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

### Git LFS Installation and Repository Download

For a complete checkout including the Raspberry Pi
kernel source archive, install Git LFS before cloning.

```bash
sudo apt-get update

sudo apt-get install -y git git-lfs

git lfs install

git clone --branch k3s \
  https://gitlab.com/limx59/oai-5gc-pi.git
```

If the repository has already been cloned, run the
following commands from the existing repository root.

```bash
sudo apt-get install -y git-lfs

git lfs install

git lfs pull
```

See the [Raspberry Pi BTF documentation](../third_party/raspberrypi-btf/README.md)
for complete source retrieval, compilation and
installation instructions.

> **Username convention:** `develop` is an example Linux and SSH username used throughout this document. Replace it with your actual username before executing the commands. Adjust the IP addresses and network interfaces to match your deployment environment.

## 1. Project Overview

The OAI-Pi K3s infrastructure provides a heterogeneous
cloud-native experimental environment for distributed
5G and AI-RAN research.

The cluster combines AMD64 and ARM64 computing resources,
GPU acceleration, virtual machines, WSL2 environments
and Raspberry Pi edge computing.

The infrastructure is designed to support reproducible
experiments across the following research areas:

- Cloud-native 5G Core deployment.
- OpenAirInterface integration.
- OCUDU deployment and experimentation.
- Open RAN and near-real-time RIC.
- FlexRIC and xApp development.
- E2SM-KPM performance measurement.
- AI-assisted radio resource management.
- GPU-accelerated AI-RAN workloads.
- Heterogeneous edge computing.
- Distributed application scheduling.

### 1.1 Current Implementation Status

| Component | Status |
|---|---|
| WireGuard VPN | Validated |
| K3s Kubernetes cluster | Validated |
| Three-server embedded etcd | Validated |
| Six-node heterogeneous cluster | Validated |
| Cilium VXLAN networking | Validated |
| Raspberry Pi ARM64 integration | Validated |
| Raspberry Pi external BTF preparation | Completed |
| Raspberry Pi Envoy adaptation | Validated |
| AMD64 and ARM64 scheduling | Validated |
| NVIDIA GPU scheduling | Validated |
| CUDA computation | Validated |
| Open5GS on K3s | Planned |
| OAI and OCUDU on K3s | Planned |
| FlexRIC on K3s | Planned |
| AI-RAN applications | MiniMind baseline validated |

The validation baseline was established in December 2026.

### 1.2 Repository Organization

| Directory | Purpose |
|---|---|
| `infrastructure/nvidia/` | NVIDIA GPU deployment and CUDA validation |
| `infrastructure/cilium/` | Cilium configuration and ARM64 adaptation |
| `open5gs/` | Planned Open5GS deployment |
| `ocudu/` | Planned OCUDU deployment |
| `flexric/` | Planned RIC and xApp integration |
| `ai-ran/` | MiniMind training and deployment |
| `scripts/` | Cluster management automation |
| `tests/` | Infrastructure and application validation |
| `docs/` | Architecture and experimental documentation |

See the [NVIDIA GPU deployment guide](infrastructure/nvidia/README.md)
for the validated GPU installation procedure.

Some directories are reserved for future implementation.
Git tracks directories once they contain files.

### 1.3 Documentation Conventions

Commands are grouped by execution environment.

| Environment | Description |
|---|---|
| Management | Raspberry Pi 5 with kubectl |
| Hub | Raspberry Pi 5 WireGuard server |
| Server | K3s control-plane node |
| Worker | K3s agent node |
| GPU Worker | P16v WSL2 |
| ARM Worker | Raspberry Pi 5 |

Commands in this document use Bash.

The deployment examples describe the experimental lab
network. Adapt IP addresses, interface names, account
names and host-specific configuration before deploying
in another environment.

Installation commands are intended for new deployments.
Existing clusters should use the verification procedures
unless an intentional configuration change is required.

Never commit WireGuard private keys, Kubernetes tokens,
kubeconfig credentials or TLS private keys to Git.

---

## 2. Physical and Logical Architecture

### 2.1 Physical Infrastructure

The experimental platform contains multiple physical
machines and several virtualization environments.

The P16v hosts two separate Kubernetes nodes.

The VMware virtual machine provides a control-plane
instance. The WSL2 environment provides access to
the NVIDIA GPU.

```mermaid
flowchart TD
    subgraph Physical["Physical Infrastructure"]
        P16["ThinkPad P16v"]
        T480["ThinkPad T480s"]
        MAC["MacBook Pro A1502"]
        ASUS["ASUS Q553UB"]
        PI["Raspberry Pi 5"]
        T14["ThinkPad T14p"]
    end

    subgraph Compute["Linux Execution Environments"]
        VM["VMware Ubuntu<br/>p16v-vm"]
        GPUWSL["WSL2 Ubuntu<br/>p16v-wsl"]
        TWSL["WSL2 Ubuntu<br/>t480s-wsl"]
        LIMA["Lima Ubuntu<br/>macbook-lima"]
        AWSL["WSL2 Ubuntu<br/>asus-wsl"]
        ARM["Raspberry Pi OS<br/>rpi5"]
    end

    P16 --> VM
    P16 --> GPUWSL
    T480 --> TWSL
    MAC --> LIMA
    ASUS --> AWSL
    PI --> ARM

    GPUWSL --> GPU["NVIDIA RTX 2000 Ada<br/>8 GB"]

    T14 --> MGMT["Remote SSH Access"]
    MGMT --> ARM

    style GPU fill:#76b900,color:#000
    style ARM fill:#f5b7b1,color:#000
    style VM fill:#aed6f1,color:#000
    style TWSL fill:#aed6f1,color:#000
    style LIMA fill:#aed6f1,color:#000
```

T14p provides remote management access and is outside
the six-node Kubernetes cluster.

### 2.2 Kubernetes Logical Architecture

The cluster uses three K3s servers with embedded etcd
and three dedicated agent nodes.

All three servers are also available for application
workload scheduling.

```mermaid
flowchart TD
    CLI["Raspberry Pi Management<br/>kubectl / Git / Python"]

    subgraph HA["K3s High Availability Control Plane"]
        S1["p16v-vm<br/>192.0.2.5<br/>Server + etcd"]
        S2["t480s-wsl<br/>192.0.2.6<br/>Server + etcd"]
        S3["macbook-lima<br/>192.0.2.7<br/>Server + etcd"]
    end

    subgraph Network["Cluster Communication"]
        VPN["WireGuard VPN"]
        CNI["Cilium VXLAN"]
    end

    subgraph Agents["Dedicated K3s Agents"]
        W1["p16v-wsl<br/>GPU Worker"]
        W2["asus-wsl<br/>CPU Worker"]
        W3["rpi5<br/>ARM64 Worker"]
    end

    CLI -->|API 6443| S1

    S1 <-->|etcd| S2
    S2 <-->|etcd| S3
    S3 <-->|etcd| S1

    S1 --- VPN
    S2 --- VPN
    S3 --- VPN

    VPN --- CNI

    CNI --- W1
    CNI --- W2
    CNI --- W3

    W1 --> GPU["CUDA Computing"]
    W3 --> EDGE["ARM Edge Computing"]

    style S1 fill:#aed6f1,color:#000
    style S2 fill:#aed6f1,color:#000
    style S3 fill:#aed6f1,color:#000
    style GPU fill:#76b900,color:#000
    style EDGE fill:#f5b7b1,color:#000
```

### 2.3 Node Responsibilities

| Node | Control Plane | etcd | Workloads | GPU | Architecture |
|---|---|---|---|---|---|
| p16v-vm | Yes | Yes | Yes | No | amd64 |
| t480s-wsl | Yes | Yes | Yes | No | amd64 |
| macbook-lima | Yes | Yes | Yes | No | amd64 |
| p16v-wsl | No | No | Yes | Yes | amd64 |
| asus-wsl | No | No | Yes | No | amd64 |
| rpi5 | No | No | Yes | No | arm64 |

### 2.4 Availability Considerations

The embedded etcd cluster contains three voting members.

A quorum requires two available members.

The control plane can tolerate one unavailable etcd
member while the remaining members retain connectivity.

The Raspberry Pi also operates as the WireGuard hub.
Its availability affects inter-node communication,
including etcd connectivity.

The current infrastructure therefore retains a shared
network dependency on the Raspberry Pi.

The management kubeconfig uses a single API endpoint.
A virtual IP or redundant API load balancer may be
introduced in a future deployment.

---

## 3. Hardware and Software Environment

### 3.1 Validated Kubernetes Nodes

| Node | Operating System | Environment | Architecture |
|---|---|---|---|
| p16v-vm | Ubuntu 26.04.1 LTS | VMware | amd64 |
| p16v-wsl | Ubuntu 26.04.1 LTS | WSL2 | amd64 |
| t480s-wsl | Ubuntu 26.04.1 LTS | WSL2 | amd64 |
| macbook-lima | Ubuntu 26.04.1 LTS | Lima | amd64 |
| asus-wsl | Ubuntu 26.04.1 LTS | WSL2 | amd64 |
| rpi5 | Debian 12 Bookworm | Raspberry Pi OS | arm64 |

### 3.2 Software Versions

| Component | Validated Version |
|---|---|
| K3s | v1.36.7+k3s1 |
| Kubernetes | v1.36.7+k3s1 |
| containerd | 2.3.7-k3s1.36 |
| etcd | 3.6.14 |
| Cilium | 1.20.5 |
| Cilium Envoy | 1.39.6 |
| NVIDIA Device Plugin | 0.20.2 |
| NVIDIA Container Toolkit | 1.20.2-1 |
| Raspberry Pi kernel | 6.12.109+rpt-rpi-v8 |
| Raspberry Pi page size | 4096 bytes |

### 3.3 Linux System Preparation

Run the following inspection commands on each Linux node.

```bash
hostname

uname -a

cat /etc/os-release

nproc

free -h

df -h /

ip -br -4 addr

ip -4 route

timedatectl status

cat /sys/fs/cgroup/cgroup.controllers
```

Verify the following requirements:

- Stable network connectivity.
- Unique Kubernetes node names.
- Synchronized system clocks.
- Sufficient CPU, memory and storage.
- Functional systemd.
- Cgroup v2 CPU and memory controllers.
- Kernel support for BPF and VXLAN.
- Non-overlapping network address ranges.

Install the common networking and administration tools
on Debian-based and Ubuntu-based systems as required.

```bash
sudo apt-get update

sudo apt-get install -y \
  curl \
  ca-certificates \
  wireguard-tools \
  iproute2 \
  iptables \
  nftables \
  iputils-ping \
  openssh-client \
  openssh-server \
  python3 \
  git
```

Verify required kernel features.

```bash
for module in wireguard vxlan overlay br_netfilter; do
    echo "=== $module ==="
    sudo modprobe "$module"
done
```

Some kernel features may be compiled directly into
the kernel and may not appear in lsmod.

Check native kernel BTF availability.

```bash
if [ -r /sys/kernel/btf/vmlinux ]; then
    ls -lh /sys/kernel/btf/vmlinux
else
    echo "Native kernel BTF is unavailable."
fi
```

The Raspberry Pi requires additional handling.
See Section 11 for the validated external BTF procedure.

### 3.4 WSL2 Systemd Preparation

Inspect the WSL configuration.

```bash
cat /etc/wsl.conf

ps -p 1 -o comm=
```

The validated WSL distributions use the following
configuration.

```ini
[boot]
systemd=true

[user]
default=develop
```

If the configuration needs modification, preserve
existing settings and restart the WSL distribution
before continuing.

The expected initialization process is systemd.

```bash
systemctl is-system-running

systemctl status ssh --no-pager
```

Enable the SSH service when remote management is required.

```bash
sudo systemctl enable --now ssh
```

The current deployment assumes that the WSL distribution
has already been started by the host environment.

---

## 4. Network Architecture and IP Planning

### 4.1 WireGuard Overlay

The Raspberry Pi operates as a central WireGuard hub.

Each endpoint establishes a tunnel to the Raspberry Pi.
Traffic between endpoints is forwarded through the hub
according to the configured firewall policy.

```mermaid
flowchart TD
    HUB["Raspberry Pi 5<br/>WireGuard Hub<br/>192.0.2.1"]

    subgraph ServerPeers["Control Plane Peers"]
        S1["P16v VMware<br/>192.0.2.5"]
        S2["T480s WSL2<br/>192.0.2.6"]
        S3["MacBook Lima<br/>192.0.2.7"]
    end

    subgraph WorkerPeers["Worker Peers"]
        W1["P16v WSL2<br/>192.0.2.3"]
        W2["ASUS WSL2<br/>192.0.2.2"]
    end

    M["T14p Management<br/>192.0.2.4"]

    HUB <-->|WireGuard| S1
    HUB <-->|WireGuard| S2
    HUB <-->|WireGuard| S3
    HUB <-->|WireGuard| W1
    HUB <-->|WireGuard| W2
    HUB <-->|WireGuard| M

    style HUB fill:#f5b7b1,color:#000
    style S1 fill:#aed6f1,color:#000
    style S2 fill:#aed6f1,color:#000
    style S3 fill:#aed6f1,color:#000
```

### 4.2 IP Address Allocation

| Endpoint | WireGuard IP | Function |
|---|---|---|
| Raspberry Pi 5 | 192.0.2.1 | Hub, ARM worker, management |
| ASUS | 192.0.2.2 | CPU worker |
| P16v WSL2 | 192.0.2.3 | GPU worker |
| T14p | 192.0.2.4 | Remote management |
| P16v VMware | 192.0.2.5 | K3s server |
| T480s WSL2 | 192.0.2.6 | K3s server |
| MacBook Lima | 192.0.2.7 | K3s server |

### 4.3 Network Address Planning

| Network | Address Range |
|---|---|
| Physical LAN | 198.51.100.0/24 |
| WireGuard VPN | 192.0.2.0/24 |
| Kubernetes Pod CIDR | 10.42.0.0/16 |
| Kubernetes Service CIDR | 10.43.0.0/16 |
| Kubernetes API Service | 10.43.0.1 |
| CoreDNS Service | 10.43.0.10 |

The physical LAN prefix must be verified against the
actual network configuration before deployment.

The Raspberry Pi LAN endpoint in the validated environment
is 10.0.0.191.

### 4.4 Required Communication Ports

| Protocol | Port | Scope | Purpose |
|---|---:|---|---|
| UDP | 51820 | Approved LAN endpoints to hub | WireGuard |
| TCP | 22 | Authorized management endpoints | SSH |
| TCP | 6443 | Cluster nodes to servers | Kubernetes API and K3s |
| TCP | 2379 | Server nodes | etcd client |
| TCP | 2380 | Server nodes | etcd peer |
| TCP | 10250 | Cluster nodes | Kubelet |
| TCP | 4240 | Cluster nodes | Cilium health |
| UDP | 8472 | Cluster nodes | Cilium VXLAN |
| ICMP | - | Approved VPN peers | Connectivity checks |

Restrict etcd communication to control-plane nodes.

Restrict VXLAN traffic to the trusted cluster network.
Do not expose UDP 8472 to public networks.

### 4.5 Kubernetes Pod Network

The cluster uses Kubernetes IPAM and Cilium VXLAN.

The following allocations were observed during validation.
Pod CIDR assignments may differ after rebuilding the cluster.

| Node | Observed Pod CIDR |
|---|---|
| p16v-vm | 10.42.0.0/24 |
| p16v-wsl | 10.42.1.0/24 |
| t480s-wsl | 10.42.2.0/24 |
| macbook-lima | 10.42.3.0/24 |
| asus-wsl | 10.42.4.0/24 |
| rpi5 | 10.42.5.0/24 |

Inspect current allocations from the management machine.

```bash
kubectl get nodes \
  -o custom-columns='NAME:.metadata.name,POD-CIDR:.spec.podCIDR,ARCH:.status.nodeInfo.architecture'
```

### 4.6 Cross-Node Packet Flow

```mermaid
flowchart TD
    P1["Application Pod<br/>AMD64"]
    V1["Cilium Endpoint"]
    X1["VXLAN Encapsulation<br/>UDP 8472"]
    WG1["Source WireGuard Interface"]
    HUB["Raspberry Pi WireGuard Hub"]
    WG2["Destination WireGuard Interface"]
    X2["VXLAN Decapsulation"]
    V2["Cilium Endpoint"]
    P2["Application Pod<br/>ARM64"]

    P1 --> V1
    V1 --> X1
    X1 --> WG1
    WG1 --> HUB
    HUB --> WG2
    WG2 --> X2
    X2 --> V2
    V2 --> P2
```

The diagram illustrates traffic between two remote
WireGuard peers. When the Raspberry Pi itself is the
destination, the hub and destination interface reside
on the same machine.

WireGuard protects traffic at the VPN layer.
Cilium manages Kubernetes Pod connectivity and policies.

The cluster retains kube-proxy for Kubernetes Service
handling.

---

## 5. WireGuard VPN Deployment

### 5.1 Deployment Strategy

Configure WireGuard before installing Kubernetes.

The Raspberry Pi provides the VPN endpoint and forwards
traffic between authorized peers.

| Setting | Value |
|---|---|
| Interface | wg-oai |
| Hub VPN address | 192.0.2.1/24 |
| Hub LAN address | 198.51.100.191 |
| Listening port | 51820/UDP |
| Client address | Individual /32 |
| Client keepalive | 25 seconds |

The following procedure provides a reproducible template
for a fresh deployment.

Do not overwrite a working WireGuard configuration.

### 5.2 Generate WireGuard Keys

Run once on the hub and on each client.

```bash
sudo sh -s <<'SH'
set -euC
umask 077

install -d -m 0700 /etc/wireguard

cd /etc/wireguard

test ! -e wg-oai.key
test ! -e wg-oai.pub

wg genkey > wg-oai.key

wg pubkey < wg-oai.key > wg-oai.pub

chmod 600 wg-oai.key
chmod 644 wg-oai.pub

echo "=== WireGuard Public Key ==="
cat wg-oai.pub
SH
```

Exchange only the public keys through a trusted channel.

The original Raspberry Pi installation uses an existing
private key named oai-private.key. Preserve that key on
the running system.

The fresh-installation examples use wg-oai.key consistently.

### 5.3 Configure the Raspberry Pi WireGuard Hub

Run on the Raspberry Pi during a fresh installation.

The script prompts for the public keys of the six
remote endpoints.

```bash
sudo python3 - <<'PYTHON'
from pathlib import Path
import base64
import os

directory = Path("/etc/wireguard")
target = directory / "wg-oai.conf"
keyfile = directory / "wg-oai.key"

if target.exists() or target.is_symlink():
    raise SystemExit("Existing WireGuard configuration found.")

private_key = keyfile.read_text().strip()

peers = {
    2: "ASUS WSL2",
    3: "P16v WSL2",
    4: "T14p",
    5: "P16v VMware",
    6: "T480s WSL2",
    7: "MacBook Lima",
}

lines = [
    "[Interface]",
    "Address = 192.0.2.1/24",
    "ListenPort = 51820",
    f"PrivateKey = {private_key}",
]

seen = set()

with open("/dev/tty", "r") as terminal_in, open("/dev/tty", "w") as terminal_out:
    for octet, name in peers.items():
        terminal_out.write(f"{name} public key: ")
        terminal_out.flush()

        key = terminal_in.readline().strip()
        decoded = base64.b64decode(key, validate=True)

        if len(decoded) != 32 or key in seen:
            raise SystemExit("Invalid or duplicate public key.")

        seen.add(key)

        lines.extend([
            "",
            f"# {name}",
            "[Peer]",
            f"PublicKey = {key}",
            f"AllowedIPs = 10.203.53.{octet}/32",
        ])

os.umask(0o077)

with target.open("x") as file:
    file.write("\n".join(lines) + "\n")

print("WireGuard hub configuration created.")
PYTHON
```

Verify file permissions.

```bash
sudo stat -c '%a %U %G %n' \
  /etc/wireguard/wg-oai.conf
```

Expected permissions:

```text
600 root root /etc/wireguard/wg-oai.conf
```

### 5.4 Configure WireGuard Clients

Run the following script independently on each client.

Select the appropriate client number according to
the IP address allocation table.

```bash
sudo python3 - <<'PYTHON'
from pathlib import Path
import base64
import os

directory = Path("/etc/wireguard")
target = directory / "wg-oai.conf"
keyfile = directory / "wg-oai.key"

if target.exists() or target.is_symlink():
    raise SystemExit("Existing WireGuard configuration found.")

with open("/dev/tty", "r") as terminal_in, open("/dev/tty", "w") as terminal_out:
    terminal_out.write("Client IP last octet (2-7): ")
    terminal_out.flush()
    octet = int(terminal_in.readline().strip())

    terminal_out.write("Raspberry Pi hub public key: ")
    terminal_out.flush()
    hub_key = terminal_in.readline().strip()

if octet not in range(2, 8):
    raise SystemExit("Invalid client address.")

if len(base64.b64decode(hub_key, validate=True)) != 32:
    raise SystemExit("Invalid hub public key.")

private_key = keyfile.read_text().strip()

config = f"""[Interface]
Address = 10.203.53.{octet}/32
PrivateKey = {private_key}

[Peer]
PublicKey = {hub_key}
Endpoint = 198.51.100.191:51820
AllowedIPs = 192.0.2.0/24
PersistentKeepalive = 25
"""

os.umask(0o077)

with target.open("x") as file:
    file.write(config)

print("WireGuard client configuration created.")
PYTHON
```

This template routes the laboratory VPN subnet through
the hub. Internet traffic continues to use the existing
default route.

The hub firewall determines which communications are
permitted between VPN clients.

### 5.5 Enable IPv4 Forwarding

Run on the Raspberry Pi hub.

```bash
sudo sh -s <<'SH'
set -euC

file=/etc/sysctl.d/99-oai-wg-forward.conf

printf 'net.ipv4.ip_forward = 1\n' > "$file"

chmod 644 "$file"

sysctl -p "$file"
SH
```

Verify forwarding.

```bash
cat /proc/sys/net/ipv4/ip_forward
```

Expected result:

```text
1
```

Configure the firewall in Section 6 before activating
a newly created hub interface.

### 5.6 Start WireGuard

After completing the hub firewall configuration,
start the hub first and then the clients.

```bash
sudo systemctl daemon-reload

sudo systemctl enable --now wg-quick@wg-oai
```

Verify service status.

```bash
systemctl is-enabled wg-quick@wg-oai

systemctl is-active wg-quick@wg-oai

ip -br -4 addr show dev wg-oai

sudo wg show wg-oai latest-handshakes

sudo wg show wg-oai transfer
```

### 5.7 Verify VPN Connectivity

Run on each client.

```bash
ping -n -c 5 -W 2 192.0.2.1

ip -4 route get 192.0.2.1

sudo wg show wg-oai latest-handshakes
```

After configuring forwarding, verify communication
between cluster nodes.

```bash
for octet in 1 2 3 5 6 7; do
    ip="10.203.53.$octet"

    echo "========== $ip =========="

    ip -4 route get "$ip"

    ping -n -q -c 3 -W 2 "$ip"
done
```

The expected route for a remote endpoint uses wg-oai.

---

## 6. Firewall and Packet Forwarding

### 6.1 Firewall Design

The Raspberry Pi runs Docker workloads alongside
WireGuard and the K3s agent.

The validated implementation uses the following
firewall components.

| Component | Responsibility |
|---|---|
| nftables | Restrict WireGuard UDP ingress |
| DOCKER-USER | Permit selected VPN forwarding |
| IPv4 forwarding | Route packets between VPN peers |
| systemd drop-ins | Restore firewall rules before WireGuard starts |

The existing Docker FORWARD policy is DROP.

```bash
sudo iptables -S FORWARD

sudo iptables -S DOCKER-USER

sudo nft list ruleset
```

The forwarding configuration requires Docker to provide
the DOCKER-USER chain and invoke it from FORWARD.

The following procedure assumes the Docker iptables
backend used in the validated laboratory environment.

### 6.2 Restrict WireGuard UDP Ingress

The following example uses the LAN source addresses
recorded in the laboratory.

Review and replace the approved LAN addresses before
applying this configuration in another environment.

Use a local console or an independent LAN SSH session
when configuring the hub firewall.

```bash
sudo sh -s <<'SH'
set -euC
umask 077

file=/etc/wireguard/oai-wg-guard.nft

cat > "$file" <<'NFT'
add table inet oai_wg_guard
flush table inet oai_wg_guard

table inet oai_wg_guard {
    chain input {
        type filter hook input priority -10; policy accept;

        iifname "eth0" ip saddr {
            198.51.100.4,
            198.51.100.82,
            198.51.100.97,
            198.51.100.188,
            198.51.100.189
        } ip daddr 198.51.100.191 udp dport 51820 counter accept

        udp dport 51820 counter drop
    }
}
NFT

nft -c -f "$file"
SH
```

This configuration restricts WireGuard ingress to the
approved physical LAN endpoints.

The firewall policy must be updated when LAN addresses
or physical interfaces change.

### 6.3 Configure Kubernetes Forwarding Rules

The following script generates the cluster communication
rules for a fresh hub deployment.

It implements the Kubernetes communication requirements
of the six-node laboratory topology.

The existing laboratory forwarding script also contains
historical management rules. Preserve those rules when
upgrading an existing hub.

```bash
sudo sh -s <<'SH'
set -euC
umask 077

file=/etc/wireguard/oai-wg-forward.sh

cat > "$file" <<'FORWARD'
#!/bin/sh
set -eu

IPTABLES=/usr/sbin/iptables
WG=wg-oai

ensure_rule() {
    if ! "$IPTABLES" -w -C DOCKER-USER \
        -i "$WG" -o "$WG" "$@" -j ACCEPT 2>/dev/null
    then
        "$IPTABLES" -w -I DOCKER-USER 1 \
            -i "$WG" -o "$WG" "$@" -j ACCEPT
    fi
}

allow_tcp() {
    ensure_rule \
        -s "10.203.53.$1/32" \
        -d "10.203.53.$2/32" \
        -p tcp --dport "$3" \
        -m conntrack \
        --ctstate NEW,ESTABLISHED \
        --ctdir ORIGINAL

    ensure_rule \
        -s "10.203.53.$2/32" \
        -d "10.203.53.$1/32" \
        -p tcp --sport "$3" \
        -m conntrack \
        --ctstate ESTABLISHED \
        --ctdir REPLY
}

nodes="2 3 5 6 7"
servers="5 6 7"

# Inter-node Kubernetes and Cilium communication.
for src in $nodes; do
    for dst in $nodes; do
        [ "$src" != "$dst" ] || continue

        ensure_rule \
            -s "10.203.53.$src/32" \
            -d "10.203.53.$dst/32" \
            -p icmp

        allow_tcp "$src" "$dst" 10250
        allow_tcp "$src" "$dst" 4240

        ensure_rule \
            -s "10.203.53.$src/32" \
            -d "10.203.53.$dst/32" \
            -p udp --dport 8472
    done
done

# Kubernetes API access.
for src in $nodes; do
    for dst in $servers; do
        [ "$src" != "$dst" ] || continue
        allow_tcp "$src" "$dst" 6443
    done
done

# Embedded etcd communication.
for src in $servers; do
    for dst in $servers; do
        [ "$src" != "$dst" ] || continue

        allow_tcp "$src" "$dst" 2379
        allow_tcp "$src" "$dst" 2380
    done
done

# Authorized T14p management access.
for dst in $nodes; do
    allow_tcp 4 "$dst" 22

    ensure_rule \
        -s 192.0.2.4/32 \
        -d "10.203.53.$dst/32" \
        -p icmp

    ensure_rule \
        -s "10.203.53.$dst/32" \
        -d 192.0.2.4/32 \
        -p icmp \
        -m conntrack --ctstate ESTABLISHED
done
FORWARD

chmod 700 "$file"

sh -n "$file"

echo "Forwarding script syntax: PASS"
SH
```

The Raspberry Pi itself uses local INPUT and OUTPUT
processing for traffic terminating on the hub.

Its local firewall must permit the required Kubernetes
and Cilium communication over wg-oai.

The forwarding script controls traffic routed between
remote WireGuard peers.

### 6.4 Validate Firewall Configuration

```bash
sudo nft -c -f /etc/wireguard/oai-wg-guard.nft

sudo sh -n /etc/wireguard/oai-wg-forward.sh

sudo iptables -w -S DOCKER-USER

cat /proc/sys/net/ipv4/ip_forward
```

### 6.5 Configure Persistent Startup Dependencies

Run on the Raspberry Pi hub during initial deployment.

```bash
sudo sh -s <<'SH'
set -euC

directory=/etc/systemd/system/wg-quick@wg-oai.service.d

mkdir -p "$directory"

cat > "$directory/10-firewall.conf" <<'UNIT'
[Unit]
Requires=docker.service
After=docker.service

[Service]
ExecStartPre=/usr/sbin/nft -f /etc/wireguard/oai-wg-guard.nft
UNIT

cat > "$directory/20-forwarding.conf" <<'UNIT'
[Service]
ExecStartPre=/bin/sh /etc/wireguard/oai-wg-forward.sh
UNIT

systemctl daemon-reload

systemctl enable docker
systemctl enable wg-quick@wg-oai
SH
```

For a fresh deployment, start Docker before WireGuard.

```bash
sudo systemctl start docker

sudo systemctl start wg-quick@wg-oai
```

Starting an already active service does not re-execute
its startup hooks.

For an existing installation, review the new rules
before applying them directly.

```bash
sudo nft -f /etc/wireguard/oai-wg-guard.nft

sudo sh /etc/wireguard/oai-wg-forward.sh
```

Avoid restarting the WireGuard hub through an SSH session
that depends on the same VPN connection.

### 6.6 Verify Persistent Configuration

```bash
systemctl is-enabled docker

systemctl is-active docker

systemctl is-enabled wg-quick@wg-oai

systemctl is-active wg-quick@wg-oai

sudo systemctl cat wg-quick@wg-oai --no-pager

sudo nft list chain inet oai_wg_guard input

sudo iptables -w -L DOCKER-USER -nv --line-numbers

cat /proc/sys/net/ipv4/ip_forward
```

The validated Raspberry Pi installation restored its
WireGuard service and forwarding configuration after
a system reboot.

The original laboratory configuration contained 261
lines in the DOCKER-USER listing at validation time.
Rule counts may vary with the topology and management
access policy.

### 6.7 Verify Kubernetes TCP Connectivity

Run after installing the corresponding Kubernetes services.

```bash
for octet in 2 3 5 6 7; do
    ip="10.203.53.$octet"

    echo "========== $ip =========="

    ports="10250 4240"

    case "$octet" in
        5|6|7)
            ports="6443 10250 4240"
            ;;
    esac

    for port in $ports; do
        if timeout 5 bash -c \
            "exec 3<>/dev/tcp/$ip/$port"
        then
            echo "TCP $port: PASS"
        else
            echo "TCP $port: FAIL"
        fi
    done
done
```

This test checks TCP connectivity only.

Validate UDP VXLAN connectivity through actual
cross-node Pod communication after Cilium deployment.

---

<!-- OAI-K3S-README-PART-1-END -->


## 7. K3s Server Deployment

### 7.1 Deployment Strategy

The initial K3s server is deployed on the P16v VMware
Ubuntu virtual machine.

The server initializes an embedded etcd cluster and
provides the first Kubernetes API endpoint.

Additional control-plane nodes join the same cluster
after the initial deployment has been validated.

| Parameter | Value |
|---|---|
| Node name | p16v-vm |
| WireGuard IP | 192.0.2.5 |
| Kubernetes API | https://192.0.2.5:6443 |
| Kubernetes distribution | K3s |
| K3s version | v1.36.7+k3s1 |
| Datastore | Embedded etcd |
| Container runtime | containerd |
| Pod CIDR | 10.42.0.0/16 |
| Service CIDR | 10.43.0.0/16 |
| Flannel | Disabled |
| Built-in network policy controller | Disabled |
| kube-proxy | Enabled |
| CNI | Cilium |

The following procedure assumes a fresh server.
Do not initialize another independent cluster when
adding a server to an existing deployment.

### 7.2 Connect to the Initial Server

From the Raspberry Pi management machine:

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.5
```

Run the remaining commands in this section on p16v-vm.

### 7.3 Verify Server Prerequisites

```bash
echo '=== System Information ==='

hostname

uname -r

cat /etc/os-release

echo '=== CPU and Memory ==='

nproc

free -h

echo '=== Disk Space ==='

df -h /

echo '=== WireGuard ==='

systemctl is-active wg-quick@wg-oai

ip -br -4 addr show dev wg-oai

echo '=== Cgroup Controllers ==='

cat /sys/fs/cgroup/cgroup.controllers

echo '=== Kernel BTF ==='

ls -lh /sys/kernel/btf/vmlinux

echo '=== Time Synchronization ==='

timedatectl status
```

Verify the WireGuard address.

```bash
ip -4 addr show dev wg-oai |
  grep -F 'inet 192.0.2.5/32'
```

Check for an existing K3s installation.

```bash
systemctl show k3s k3s-agent \
  -p Id \
  -p LoadState \
  -p ActiveState \
  --no-pager
```

### 7.4 Configure the Initial K3s Server

Create the K3s configuration directory and configuration
file before starting the server.

```bash
sudo sh -s <<'SH'
set -euC
umask 077

install -d -m 0700 /etc/rancher/k3s

cat > /etc/rancher/k3s/config.yaml <<'YAML'
node-name: p16v-vm
node-ip: 192.0.2.5
advertise-address: 192.0.2.5

tls-san:
  - 192.0.2.5

cluster-init: true

cluster-cidr: 10.42.0.0/16
service-cidr: 10.43.0.0/16

flannel-backend: none
disable-network-policy: true
YAML

chmod 600 /etc/rancher/k3s/config.yaml

cat /etc/rancher/k3s/config.yaml
SH
```

### 7.5 Configuration Explanation

| Parameter | Purpose |
|---|---|
| node-name | Set the Kubernetes node identity |
| node-ip | Select the WireGuard node address |
| advertise-address | Advertise the API server address |
| tls-san | Include the VPN address in the API certificate |
| cluster-init | Initialize embedded etcd |
| cluster-cidr | Define the Kubernetes Pod network |
| service-cidr | Define the Kubernetes Service network |
| flannel-backend | Disable the default Flannel CNI |
| disable-network-policy | Disable the built-in policy controller |

The initial server uses cluster-init.

Additional servers use the existing server URL and
a server token.

The network configuration must remain consistent
across all K3s servers.

### 7.6 Install the K3s Server

Download the K3s installer and install the pinned version.

The following procedure separates installation from
service startup to allow systemd configuration before
the first launch.

```bash
(
  set -eu

  installer=$(mktemp)

  trap 'rm -f "$installer"' EXIT

  curl -fsSL https://get.k3s.io -o "$installer"

  sudo env \
    INSTALL_K3S_VERSION='v1.36.7+k3s1' \
    INSTALL_K3S_SKIP_ENABLE=true \
    INSTALL_K3S_SKIP_START=true \
    sh "$installer" server

  sudo systemctl daemon-reload

  sudo k3s --version

  systemctl show k3s \
    -p LoadState \
    -p ActiveState \
    -p UnitFileState \
    --no-pager
)
```

### 7.7 Configure WireGuard Startup Dependencies

Ensure that the server starts after the WireGuard
interface has been configured.

```bash
sudo sh -s <<'SH'
set -euC

directory=/etc/systemd/system/k3s.service.d

mkdir -p "$directory"

cat > "$directory/10-wireguard.conf" <<'UNIT'
[Unit]
Wants=network-online.target wg-quick@wg-oai.service
After=network-online.target wg-quick@wg-oai.service
StartLimitIntervalSec=0

[Service]
ExecStartPre=/bin/sh -c 'ip -4 addr show dev wg-oai | grep -Fq "inet 192.0.2.5/32"'
Restart=always
RestartSec=15s
UNIT

systemctl daemon-reload
SH
```

This dependency checks the presence of the expected
interface address before launching K3s.

A configured WireGuard interface does not guarantee
that every remote peer is reachable.

### 7.8 Start the Initial Server

```bash
sudo systemctl enable --now wg-quick@wg-oai

sudo systemctl enable --now k3s
```

Verify the service.

```bash
systemctl show k3s \
  -p ActiveState \
  -p SubState \
  -p MainPID \
  -p NRestarts \
  -p UnitFileState \
  --no-pager
```

Check startup logs.

```bash
sudo journalctl -u k3s \
  -n 50 --no-pager
```

### 7.9 Verify Kubernetes API Availability

```bash
sudo k3s kubectl \
  --request-timeout=15s \
  get --raw='/readyz'

echo
```

```bash
sudo k3s kubectl get nodes -o wide

sudo k3s kubectl get pods -A -o wide
```

Before installing Cilium, the node may report NotReady
because the network plugin has not been initialized.

This is expected during initial bootstrap with
Flannel disabled.

### 7.10 Verify Server Credentials

Check the existence and permissions of the generated
credential files without displaying their contents.

```bash
sudo stat -c '%n %a %s bytes' \
  /var/lib/rancher/k3s/server/token \
  /var/lib/rancher/k3s/server/agent-token \
  /etc/rancher/k3s/k3s.yaml
```

| File | Purpose |
|---|---|
| `/var/lib/rancher/k3s/server/token` | Server registration and datastore recovery |
| `/var/lib/rancher/k3s/server/agent-token` | Agent registration |
| `/etc/rancher/k3s/k3s.yaml` | Administrative kubeconfig |

The default agent token may refer to the server token.
Protect both credentials accordingly.

Store a secure backup of the server token alongside
the disaster recovery procedure.

---

## 8. Cilium CNI Deployment

### 8.1 Network Design

The cluster uses Cilium as its Kubernetes CNI.

The validated configuration retains kube-proxy and
uses VXLAN tunneling over the WireGuard network.

| Configuration | Value |
|---|---|
| Cilium version | 1.20.5 |
| IPAM | Kubernetes |
| Routing mode | Tunnel |
| Tunnel protocol | VXLAN |
| VXLAN port | UDP 8472 |
| kubeProxyReplacement | false |
| Operator replicas | 1 |
| Kubernetes API host | 192.0.2.5 |
| Kubernetes API port | 6443 |
| Pod network | 10.42.0.0/16 |
| Service network | 10.43.0.0/16 |

The explicit Kubernetes API endpoint allows Cilium
initialization to reach the API server before normal
Pod networking has been established.

### 8.2 Verify the Initial Server

Run on p16v-vm.

```bash
sudo k3s kubectl get nodes -o wide

sudo k3s kubectl get pods -A

sudo k3s kubectl get service kubernetes

sudo k3s kubectl get --raw='/readyz'

echo
```

Check kernel networking support.

```bash
sudo modprobe vxlan

sudo modprobe overlay

sudo modprobe br_netfilter

ls -lh /sys/kernel/btf/vmlinux

cat /sys/fs/cgroup/cgroup.controllers
```

### 8.3 Install Cilium CLI

The initial management server uses AMD64.

The following procedure downloads the stable CLI
release and validates its published SHA256 checksum.

The Cilium chart version is pinned separately.

```bash
(
  set -euo pipefail

  workdir=$(mktemp -d)

  trap 'rm -rf "$workdir"' EXIT

  cd "$workdir"

  cli_version=$(curl -fsSL \
    https://raw.githubusercontent.com/cilium/cilium-cli/main/stable.txt)

  archive=cilium-linux-amd64.tar.gz

  base_url="https://github.com/cilium/cilium-cli/releases/download/$cli_version"

  curl -fsSLO "$base_url/$archive"

  curl -fsSLO "$base_url/$archive.sha256sum"

  sha256sum --check "$archive.sha256sum"

  tar -xzf "$archive" cilium

  sudo install -m 0755 cilium /usr/local/bin/cilium

  /usr/local/bin/cilium version --client
)
```

### 8.4 Install Cilium

Run once during initial cluster deployment.

```bash
sudo env \
  KUBECONFIG=/etc/rancher/k3s/k3s.yaml \
  /usr/local/bin/cilium install \
  --version 1.20.5 \
  --set kubeProxyReplacement=false \
  --set ipam.mode=kubernetes \
  --set routingMode=tunnel \
  --set tunnelProtocol=vxlan \
  --set operator.replicas=1 \
  --set-string k8sServiceHost=192.0.2.5 \
  --set-string k8sServicePort=6443
```

The deployment creates the Cilium agent, operator,
Envoy DaemonSet and related Kubernetes resources.

The Raspberry Pi Envoy adaptation described in
Section 12 is required for the validated ARM64 kernel.

### 8.5 Monitor Cilium Initialization

```bash
sudo k3s kubectl -n kube-system get pods -o wide

sudo k3s kubectl -n kube-system get ds

sudo k3s kubectl -n kube-system get deployments
```

Wait for the Cilium agent.

```bash
sudo k3s kubectl -n kube-system rollout status \
  daemonset/cilium \
  --timeout=300s
```

Wait for the operator.

```bash
sudo k3s kubectl -n kube-system rollout status \
  deployment/cilium-operator \
  --timeout=300s
```

Verify the initial server node.

```bash
sudo k3s kubectl wait \
  --for=condition=Ready \
  node/p16v-vm \
  --timeout=300s
```

### 8.6 Verify Cilium Status

```bash
sudo env \
  KUBECONFIG=/etc/rancher/k3s/k3s.yaml \
  /usr/local/bin/cilium status
```

Inspect the running agent.

```bash
pod=$(sudo k3s kubectl -n kube-system \
  get pods \
  -l k8s-app=cilium \
  --field-selector spec.nodeName=p16v-vm \
  -o jsonpath='{.items[0].metadata.name}')

sudo k3s kubectl -n kube-system exec \
  "$pod" -c cilium-agent -- \
  cilium-dbg status
```

Expected operational properties:

```text
Kubernetes: Ok
KubeProxyReplacement: False
Cilium: Ok
Cilium health daemon: Ok
Routing: Network: Tunnel [vxlan]
Masquerading: IPTables
```

The exact status output depends on the Cilium release
and enabled features.

### 8.7 Inspect Cilium Configuration

```bash
sudo k3s kubectl -n kube-system \
  get configmap cilium-config -o yaml |
  grep -E 'ipam:|routing-mode:|tunnel-protocol:|kube-proxy-replacement:'
```

Inspect the configured API endpoint.

```bash
sudo k3s kubectl -n kube-system \
  get daemonset cilium -o yaml |
  grep -A 2 KUBERNETES_SERVICE
```

### 8.8 Verify CoreDNS

```bash
sudo k3s kubectl -n kube-system get pods \
  -l k8s-app=kube-dns -o wide

sudo k3s kubectl -n kube-system get svc kube-dns
```

Run an initial DNS test.

```bash
sudo k3s kubectl run oai-dns-bootstrap-test \
  --image=busybox:1.37 \
  --restart=Never \
  --command -- sleep 300
```

```bash
sudo k3s kubectl wait \
  --for=condition=Ready \
  pod/oai-dns-bootstrap-test \
  --timeout=180s
```

```bash
sudo k3s kubectl exec oai-dns-bootstrap-test -- \
  nslookup kubernetes.default.svc.cluster.local

sudo k3s kubectl exec oai-dns-bootstrap-test -- \
  nslookup github.com
```

Remove the test Pod after checking its output.

```bash
sudo k3s kubectl delete pod \
  oai-dns-bootstrap-test \
  --ignore-not-found
```

### 8.9 Cilium Initialization Troubleshooting

Inspect Cilium Pods.

```bash
sudo k3s kubectl -n kube-system get pods \
  -l k8s-app=cilium -o wide
```

Inspect initialization logs.

```bash
pod=$(sudo k3s kubectl -n kube-system \
  get pods -l k8s-app=cilium \
  -o jsonpath='{.items[0].metadata.name}')

sudo k3s kubectl -n kube-system \
  logs "$pod" -c config --tail=100

sudo k3s kubectl -n kube-system \
  describe pod "$pod"
```

If Cilium initialization cannot reach the Kubernetes
API, verify the following items:

- WireGuard interface and routing.
- Connectivity to TCP 6443.
- API server certificate addresses.
- Explicit k8sServiceHost and k8sServicePort.
- Kubernetes service availability.
- Firewall forwarding rules.

The two-node deployment used an explicit API address
to resolve the Cilium initialization problem.

The configured Cilium API endpoint remains a dependency
during startup. A redundant endpoint is recommended
for future availability improvements.

---

## 9. K3s High Availability and Embedded etcd

### 9.1 High Availability Architecture

The validated deployment uses three K3s server nodes
with embedded etcd.

```mermaid
flowchart TD
    Client["Kubernetes Management Client"]

    subgraph Servers["K3s Server Instances"]
        A["p16v-vm<br/>192.0.2.5:6443"]
        B["t480s-wsl<br/>192.0.2.6:6443"]
        C["macbook-lima<br/>192.0.2.7:6443"]
    end

    subgraph Database["Embedded etcd Cluster"]
        E1["etcd Member 1<br/>p16v-vm"]
        E2["etcd Member 2<br/>t480s-wsl"]
        E3["etcd Member 3<br/>macbook-lima"]
    end

    Client -->|Configured endpoint| A
    Client -.->|Alternative endpoint| B
    Client -.->|Alternative endpoint| C

    A --> E1
    B --> E2
    C --> E3

    E1 <-->|Raft 2380| E2
    E2 <-->|Raft 2380| E3
    E3 <-->|Raft 2380| E1

    style E1 fill:#d5f5e3,color:#000
    style E2 fill:#d5f5e3,color:#000
    style E3 fill:#d5f5e3,color:#000
```

### 9.2 etcd Quorum

| Voting Members | Required Quorum | Tolerated Failures |
|---:|---:|---:|
| 1 | 1 | 0 |
| 2 | 2 | 0 |
| 3 | 2 | 1 |
| 5 | 3 | 2 |

During expansion from one to three servers, the
two-member stage requires both members to remain
available.

Add one server at a time and verify etcd health
before continuing.

### 9.3 Verify Network Connectivity

Run on the joining control-plane node.

For the second server, test the initial server.

```bash
ip -4 route get 192.0.2.5

ping -n -q -c 10 -W 2 192.0.2.5

for port in 6443 2379 2380 10250 4240; do
    if timeout 5 bash -c \
        "exec 3<>/dev/tcp/192.0.2.5/$port"
    then
        echo "TCP $port: PASS"
    else
        echo "TCP $port: FAIL"
    fi
done
```

Before adding the third server, check connectivity
to both existing servers.

```bash
for ip in 192.0.2.5 192.0.2.6; do

    echo "========== $ip =========="

    ip -4 route get "$ip"

    ping -n -q -c 10 -W 2 "$ip"

    for port in 6443 2379 2380 10250 4240; do
        if timeout 5 bash -c \
            "exec 3<>/dev/tcp/$ip/$port"
        then
            echo "TCP $port: PASS"
        else
            echo "TCP $port: FAIL"
        fi
    done
done
```

Verify bidirectional firewall rules between all
control-plane nodes.

### 9.4 Create an etcd Snapshot

Run on an existing healthy server before adding
another voting member.

```bash
snapshot="before-server-join-$(date +%Y%m%d-%H%M%S)"

sudo k3s etcd-snapshot save \
  --name "$snapshot"

sudo k3s etcd-snapshot ls |
  grep -F "$snapshot"
```

The MacBook deployment used the following snapshot
during validation.

```text
before-macbook-join-p16v-vm-1797136641
```

The default laboratory snapshot directory is:

```text
/var/lib/rancher/k3s/server/db/snapshots/
```

Copy snapshots and the corresponding server token
to protected storage outside the server.

A local snapshot alone does not protect against
complete loss of the server filesystem.

### 9.5 Install Additional K3s Servers

The following procedure applies to:

| Node | WireGuard IP |
|---|---|
| t480s-wsl | 192.0.2.6 |
| macbook-lima | 192.0.2.7 |

Run on the joining server.

```bash
(
  set -eu

  installer=$(mktemp)

  trap 'rm -f "$installer"' EXIT

  curl -fsSL https://get.k3s.io -o "$installer"

  sudo env \
    INSTALL_K3S_VERSION='v1.36.7+k3s1' \
    INSTALL_K3S_SKIP_ENABLE=true \
    INSTALL_K3S_SKIP_START=true \
    sh "$installer" server

  sudo systemctl daemon-reload

  sudo k3s --version

  systemctl show k3s \
    -p LoadState \
    -p ActiveState \
    -p UnitFileState \
    --no-pager
)
```

### 9.6 Transfer the Server Registration Token

Run on the joining server.

The example retrieves the registration token through
an authenticated SSH connection to p16v-vm.

Verify the SSH host identity before transferring
credentials.

The temporary file is stored in memory.

```bash
# Replace "develop" with your actual SSH username.
(
  set -euo pipefail

  umask 077

  sudo -v

  sudo install -d -m 0700 /etc/rancher/k3s

  destination=/etc/rancher/k3s/server-token

  sudo test ! -e "$destination"
  sudo test ! -L "$destination"

  tmp=$(mktemp /dev/shm/k3s-token.XXXXXX)

  trap 'rm -f "$tmp"; unset server_password' EXIT

  read -rsp "Remote server sudo password: " server_password
  echo

  printf '%s\n' "$server_password" |
    ssh -T -o ConnectTimeout=10 developer@192.0.2.5 \
      'sudo -S -p "" cat /var/lib/rancher/k3s/server/token' \
      > "$tmp"

  unset server_password

  test "$(awk 'END {print NR}' "$tmp")" -eq 1

  grep -Eq '^K10[0-9a-fA-F]{64}::server:.+' "$tmp"

  sudo install -o root -g root -m 0600 \
    "$tmp" "$destination"

  sudo stat -c '%n %a %s bytes' "$destination"
)
```

The credential remains outside the source repository.

### 9.7 Configure the Additional Server

The following script determines the server identity
from its WireGuard address.

Run independently on each joining server.

```bash
sudo bash <<'BASH'
set -euo pipefail
set -C
umask 077

address=$(ip -o -4 addr show dev wg-oai |
  awk '{print $4}')

case "$address" in
    192.0.2.6/32)
        node=t480s-wsl
        ip=192.0.2.6
        ;;
    192.0.2.7/32)
        node=macbook-lima
        ip=192.0.2.7
        ;;
    *)
        echo "Unexpected WireGuard address: $address"
        exit 1
        ;;
esac

test -s /etc/rancher/k3s/server-token

cat > /etc/rancher/k3s/config.yaml <<YAML
server: https://192.0.2.5:6443
token-file: /etc/rancher/k3s/server-token

node-name: $node
node-ip: $ip
advertise-address: $ip

tls-san:
  - $ip

cluster-cidr: 10.42.0.0/16
service-cidr: 10.43.0.0/16

flannel-backend: none
disable-network-policy: true
YAML

chmod 600 /etc/rancher/k3s/config.yaml

directory=/etc/systemd/system/k3s.service.d

mkdir -p "$directory"

cat > "$directory/10-wireguard.conf" <<UNIT
[Unit]
Wants=network-online.target wg-quick@wg-oai.service
After=network-online.target wg-quick@wg-oai.service
StartLimitIntervalSec=0

[Service]
ExecStartPre=/bin/sh -c 'ip -4 addr show dev wg-oai | grep -Fq "inet $address"'
Restart=always
RestartSec=15s
UNIT

systemctl daemon-reload

echo "=== Server Configuration ==="

cat /etc/rancher/k3s/config.yaml

echo "=== Startup Dependencies ==="

cat "$directory/10-wireguard.conf"
BASH
```

The joining server configuration intentionally omits
cluster-init.

### 9.8 Start the Joining Server

```bash
sudo systemctl enable --now wg-quick@wg-oai

sudo systemctl enable --now k3s
```

Verify the service.

```bash
systemctl show k3s \
  -p ActiveState \
  -p SubState \
  -p MainPID \
  -p NRestarts \
  -p UnitFileState \
  --no-pager

sudo journalctl -u k3s \
  -n 30 --no-pager
```

Verify Kubernetes registration.

```bash
sudo k3s kubectl get nodes -o wide

sudo k3s kubectl get --raw='/readyz'

echo
```

Wait for the joining server to become Ready.

```bash
node=$(sudo awk '/^node-name:/ {print $2}' \
  /etc/rancher/k3s/config.yaml)

sudo k3s kubectl wait \
  --for=condition=Ready \
  "node/$node" \
  --timeout=300s
```

Verify etcd health before adding the next server.

### 9.9 Verify Embedded etcd

Run on a control-plane node with a compatible
etcdctl client installed.

The laboratory used etcdctl on t480s-wsl.

```bash
etcdctl version
```

Define a reusable etcd verification function.

```bash
etcd_check() {
    local cert=/var/lib/rancher/k3s/server/tls/etcd

    sudo etcdctl \
      --cacert="$cert/server-ca.crt" \
      --cert="$cert/client.crt" \
      --key="$cert/client.key" \
      --endpoints="https://127.0.0.1:2379" \
      --dial-timeout=5s \
      --command-timeout=15s \
      "$@"
}
```

Verify membership.

```bash
etcd_check member list -w table
```

Verify all current endpoints.

```bash
etcd_check endpoint health --cluster -w table
```

Inspect Raft replication status.

```bash
etcd_check endpoint status --cluster -w table
```

Check active alarms.

```bash
etcd_check alarm list
```

### 9.10 Validated etcd Membership

The following membership was recorded after adding
the MacBook Lima server.

| Node | Client Endpoint | Peer Endpoint | Voting Member |
|---|---|---|---|
| p16v-vm | 192.0.2.5:2379 | 192.0.2.5:2380 | Yes |
| t480s-wsl | 192.0.2.6:2379 | 192.0.2.6:2380 | Yes |
| macbook-lima | 192.0.2.7:2379 | 192.0.2.7:2380 | Yes |

Recorded validation results:

| Property | Result |
|---|---|
| etcd version | 3.6.14 |
| Voting members | 3 |
| Healthy endpoints | 3/3 |
| Learners | 0 |
| Active alarms | 0 |
| Leader during validation | p16v-vm |
| Raft term during validation | 121 |

The elected leader and Raft term may change during
normal cluster operation.

### 9.11 Verify All Kubernetes API Servers

Run on a control-plane node.

```bash
for ip in 192.0.2.5 192.0.2.6 192.0.2.7; do

    echo "========== API Server $ip =========="

    echo '=== Readiness ==='

    sudo k3s kubectl \
      --server="https://$ip:6443" \
      --request-timeout=10s \
      get --raw='/readyz'

    echo

    echo '=== Liveness ==='

    sudo k3s kubectl \
      --server="https://$ip:6443" \
      --request-timeout=10s \
      get --raw='/livez'

    echo

    echo '=== Cluster Nodes ==='

    sudo k3s kubectl \
      --server="https://$ip:6443" \
      --request-timeout=10s \
      get nodes
done
```

All three API endpoints returned successful readiness
and liveness responses during validation.

### 9.12 Control-Plane Workload Scheduling

Inspect scheduling restrictions.

```bash
for node in p16v-vm t480s-wsl macbook-lima; do

    echo "========== $node =========="

    sudo k3s kubectl describe node "$node" |
      grep -E 'Roles:|Taints:|Unschedulable:'
done
```

Validated configuration:

```text
Roles:              control-plane,etcd
Taints:             <none>
Unschedulable:      false
```

The control-plane nodes can participate in workload
execution without installing a second K3s agent service.

Reserve sufficient CPU, memory and storage I/O for
the Kubernetes control plane and etcd.

---

## 10. K3s Worker Deployment

### 10.1 Worker Node Design

The validated cluster contains three dedicated agents.

| Node | IP Address | Architecture | Registration Endpoint |
|---|---|---|---|
| p16v-wsl | 192.0.2.3 | amd64 | 192.0.2.5:6443 |
| asus-wsl | 192.0.2.2 | amd64 | 192.0.2.6:6443 |
| rpi5 | 192.0.2.1 | arm64 | 192.0.2.6:6443 |

The worker nodes do not participate in etcd voting.

An unavailable dedicated worker reduces workload
capacity. Applications running on that worker may
be interrupted or rescheduled.

The Raspberry Pi additionally provides the shared
WireGuard hub and has a wider network failure impact.

Complete Section 11 before starting the Raspberry Pi
agent for the first time.

### 10.2 Worker Prerequisites

Run on each target worker.

```bash
hostname

uname -r

uname -m

nproc

free -h

df -h /

cat /sys/fs/cgroup/cgroup.controllers

systemctl is-active wg-quick@wg-oai

ip -br -4 addr show dev wg-oai
```

Check the available runtime BTF files.

```bash
kernel=$(uname -r)

for file in \
  /sys/kernel/btf/vmlinux \
  "/lib/modules/$kernel/vmlinux-$kernel"
do
    if [ -r "$file" ]; then
        ls -lh "$file"
    fi
done
```

Verify API connectivity.

```bash
for ip in 192.0.2.5 192.0.2.6 192.0.2.7; do

    echo "========== $ip =========="

    ip -4 route get "$ip"

    if timeout 5 bash -c \
        "exec 3<>/dev/tcp/$ip/6443"
    then
        echo "API: PASS"
    else
        echo "API: FAIL"
    fi
done
```

### 10.3 Install K3s Agent

The installer automatically selects the appropriate
AMD64 or ARM64 binary.

```bash
(
  set -eu

  installer=$(mktemp)

  trap 'rm -f "$installer"' EXIT

  curl -fsSL https://get.k3s.io -o "$installer"

  sudo env \
    INSTALL_K3S_VERSION='v1.36.7+k3s1' \
    INSTALL_K3S_SKIP_ENABLE=true \
    INSTALL_K3S_SKIP_START=true \
    sh "$installer" agent

  sudo systemctl daemon-reload

  sudo /usr/local/bin/k3s --version

  file /usr/local/bin/k3s

  systemctl show k3s-agent \
    -p LoadState \
    -p ActiveState \
    -p UnitFileState \
    --no-pager
)
```

### 10.4 Retrieve the Agent Registration Token

Run on the joining worker.

Select an existing server according to the worker
WireGuard address.

```bash
# Replace "develop" with your actual SSH username.
(
  set -euo pipefail
  umask 077

  address=$(ip -o -4 addr show dev wg-oai |
    awk '{print $4}')

  case "$address" in
      192.0.2.3/32)
          server=192.0.2.5
          ;;
      192.0.2.2/32)
          server=192.0.2.5
          ;;
      192.0.2.1/24)
          server=192.0.2.6
          ;;
      *)
          echo "Unexpected WireGuard address."
          exit 1
          ;;
  esac

  sudo -v

  sudo install -d -m 0700 /etc/rancher/k3s

  destination=/etc/rancher/k3s/agent-token

  sudo test ! -e "$destination"
  sudo test ! -L "$destination"

  tmp=$(mktemp /dev/shm/k3s-token.XXXXXX)

  trap 'rm -f "$tmp"; unset server_password' EXIT

  read -rsp "Remote server sudo password: " server_password
  echo

  printf '%s\n' "$server_password" |
    ssh -T -o ConnectTimeout=10 "develop@$server" \
      'sudo -S -p "" cat /var/lib/rancher/k3s/server/agent-token' \
      > "$tmp"

  unset server_password

  test "$(awk 'END {print NR}' "$tmp")" -eq 1

  grep -Eq '^K10[0-9a-fA-F]{64}::(server|agent):.+' "$tmp"

  sudo install -o root -g root -m 0600 \
    "$tmp" "$destination"

  sudo stat -c '%n %a %s bytes' "$destination"
)
```

The token retrieval server may differ from the
registration endpoint when both belong to the same
cluster and share the agent credential.

The worker requires authorized SSH access to the
selected server for this transfer. Where forwarding
policy does not permit worker-to-server SSH, use a
separately authorized credential delivery mechanism.

### 10.5 Configure Worker Identity

The following script selects the configuration
according to the local WireGuard address.

```bash
sudo bash <<'BASH'
set -euo pipefail
set -C
umask 077

address=$(ip -o -4 addr show dev wg-oai |
  awk '{print $4}')

case "$address" in
    192.0.2.3/32)
        node=p16v-wsl
        ip=192.0.2.3
        server=192.0.2.5
        ;;
    192.0.2.2/32)
        node=asus-wsl
        ip=192.0.2.2
        server=192.0.2.6
        ;;
    192.0.2.1/24)
        node=rpi5
        ip=192.0.2.1
        server=192.0.2.6
        ;;
    *)
        echo "Unexpected WireGuard address: $address"
        exit 1
        ;;
esac

test -s /etc/rancher/k3s/agent-token

cat > /etc/rancher/k3s/config.yaml <<YAML
server: https://$server:6443
token-file: /etc/rancher/k3s/agent-token

node-name: $node
node-ip: $ip
YAML

chmod 600 /etc/rancher/k3s/config.yaml

cat /etc/rancher/k3s/config.yaml
BASH
```

### 10.6 Configure Worker Startup Dependencies

Configure the K3s agent to start after WireGuard.

The Raspberry Pi additionally uses Docker as a dependency
of its WireGuard firewall configuration.

```bash
sudo bash <<'BASH'
set -euo pipefail
set -C

address=$(ip -o -4 addr show dev wg-oai |
  awk '{print $4}')

case "$address" in
    192.0.2.1/24)
        dependencies="network-online.target docker.service wg-quick@wg-oai.service"
        ;;
    192.0.2.2/32|192.0.2.3/32)
        dependencies="network-online.target wg-quick@wg-oai.service"
        ;;
    *)
        echo "Unexpected WireGuard address."
        exit 1
        ;;
esac

directory=/etc/systemd/system/k3s-agent.service.d

mkdir -p "$directory"

cat > "$directory/10-wireguard.conf" <<UNIT
[Unit]
Wants=network-online.target wg-quick@wg-oai.service
After=$dependencies
StartLimitIntervalSec=0

[Service]
ExecStartPre=/bin/sh -c 'ip -4 addr show dev wg-oai | grep -Fq "inet $address"'
Restart=always
RestartSec=15s
UNIT

systemctl daemon-reload

cat "$directory/10-wireguard.conf"
BASH
```

### 10.7 Start the K3s Agent

For Raspberry Pi, finish the kernel and BTF preparation
in Section 11 before running this step.

```bash
sudo systemctl enable --now wg-quick@wg-oai

sudo systemctl enable --now k3s-agent
```

Verify the service.

```bash
systemctl show k3s-agent \
  -p ActiveState \
  -p SubState \
  -p UnitFileState \
  -p MainPID \
  -p NRestarts \
  -p Restart \
  -p RestartUSec \
  --no-pager
```

Inspect startup logs.

```bash
sudo journalctl -u k3s-agent \
  -n 50 --no-pager
```

Expected service properties:

```text
ActiveState=active
SubState=running
UnitFileState=enabled
Restart=always
RestartUSec=15s
```

### 10.8 Verify Worker Registration

Run on an existing control-plane node.

```bash
sudo k3s kubectl get nodes \
  -L kubernetes.io/arch

sudo k3s kubectl get nodes -o wide
```

Wait for an individual worker.

Example for ASUS:

```bash
sudo k3s kubectl wait \
  --for=condition=Ready \
  node/asus-wsl \
  --timeout=300s
```

Inspect system Pods scheduled on the worker.

```bash
sudo k3s kubectl -n kube-system get pods \
  --field-selector spec.nodeName=asus-wsl \
  -o wide
```

Inspect scheduling and resource conditions.

```bash
sudo k3s kubectl describe node asus-wsl |
  grep -E 'Roles:|Taints:|Unschedulable:|Ready|Pressure'
```

A newly registered worker may remain NotReady while
Cilium downloads its images and installs the CNI binaries.

### 10.9 Verify All Node Scheduling Conditions

Run after all six nodes have joined the cluster.

```bash
sudo k3s kubectl get nodes \
  -o custom-columns='NAME:.metadata.name,TAINTS:.spec.taints,UNSCHEDULABLE:.spec.unschedulable'
```

Inspect cluster resources.

```bash
sudo k3s kubectl top nodes
```

Inspect Cilium deployment status.

```bash
sudo k3s kubectl -n kube-system get ds |
  grep -E 'NAME|cilium'

sudo k3s kubectl -n kube-system get pods -o wide |
  grep cilium
```

### 10.10 Validated Six-Node Cluster

The following node status was recorded after the
Raspberry Pi integration and Envoy adaptation.

```text
NAME           STATUS   ROLES                VERSION        ARCH
asus-wsl       Ready    <none>               v1.36.7+k3s1   amd64
macbook-lima   Ready    control-plane,etcd   v1.36.7+k3s1   amd64
p16v-vm        Ready    control-plane,etcd   v1.36.7+k3s1   amd64
p16v-wsl       Ready    <none>               v1.36.7+k3s1   amd64
rpi5           Ready    <none>               v1.36.7+k3s1   arm64
t480s-wsl      Ready    control-plane,etcd   v1.36.7+k3s1   amd64
```

| Validation Item | Result |
|---|---|
| Total Kubernetes nodes | 6 |
| Ready nodes | 6 |
| Control-plane nodes | 3 |
| Embedded etcd voting members | 3 |
| Dedicated worker nodes | 3 |
| Schedulable nodes | 6 |
| AMD64 nodes | 5 |
| ARM64 nodes | 1 |
| NVIDIA GPU nodes | 1 |

---

<!-- OAI-K3S-README-PART-2-END -->


## 11. Raspberry Pi 5 Kernel and BTF Adaptation

### 11.1 Background

The Raspberry Pi 5 serves three roles in the OAI-Pi
experimental infrastructure.

- ARM64 Kubernetes worker.
- WireGuard VPN hub.
- Kubernetes management and development machine.

The Raspberry Pi also hosts existing Docker-based
OAI, OCUDU and 5G Core experiments.

The integration therefore preserves the existing
Raspberry Pi operating system and running kernel.

The validated deployment uses an externally generated
BPF Type Format (BTF) file and a Raspberry Pi-compatible
Cilium Envoy deployment.

### 11.2 Validated Raspberry Pi Environment

| Component | Value |
|---|---|
| Hardware | Raspberry Pi 5 |
| CPU architecture | ARM64 / aarch64 |
| CPU cores | 4 |
| Physical memory | 8 GB |
| Operating system | Raspberry Pi OS Bookworm |
| Kernel | 6.12.109+rpt-rpi-v8 |
| Kernel package | 1:6.12.109-1+rpt1 |
| Kernel page size | 4096 bytes |
| Virtual address width | 39 bits |
| Physical address width | 48 bits |
| Kubernetes node name | rpi5 |
| WireGuard IP | 192.0.2.1 |
| Kubernetes role | Agent |
| Container runtime | K3s containerd |

### 11.3 Kernel Compatibility Assessment

Run the following commands on the Raspberry Pi.

```bash
echo '=== Kernel Version ==='

uname -a

echo '=== Architecture ==='

uname -m

echo '=== Page Size ==='

getconf PAGESIZE

echo '=== Kernel Configuration ==='

grep -E 'CONFIG_(BPF|BPF_SYSCALL|BPF_JIT|CGROUP_BPF|MEMCG|VXLAN|GENEVE|NET_CLS_ACT|NET_ACT_BPF|DEBUG_INFO|ARM64_VA_BITS|ARM64_PA_BITS|ARM64_4K_PAGES)' \
  "/boot/config-$(uname -r)"
```

Check native kernel BTF availability.

```bash
if [ -r /sys/kernel/btf/vmlinux ]; then
    ls -lh /sys/kernel/btf/vmlinux
else
    echo 'Native kernel BTF is unavailable.'
fi
```

The original Raspberry Pi kernel configuration included:

```text
CONFIG_BPF=y
CONFIG_BPF_SYSCALL=y
CONFIG_BPF_JIT=y
CONFIG_MEMCG=y
CONFIG_CGROUP_BPF=y
CONFIG_ARM64_4K_PAGES=y
CONFIG_ARM64_VA_BITS=39
CONFIG_ARM64_PA_BITS=48
CONFIG_NET_CLS_ACT=y
CONFIG_VXLAN=m
CONFIG_DEBUG_INFO_NONE=y
```

The running kernel did not provide built-in debugging
information or native kernel BTF.

The newer Raspberry Pi 6.12.119 kernel packages were
also inspected during the experiment.

| Kernel Package | Page Size | Native BTF |
|---|---:|---|
| 6.12.109+rpt-rpi-v8 | 4 KB | Disabled |
| 6.12.119+rpt-rpi-v8 | 4 KB | Disabled |
| 6.12.119+rpt-rpi-2712 | 16 KB | Disabled |

The experiment retained the existing 6.12.109 kernel.

### 11.4 External BTF Generation Architecture

```mermaid
flowchart TD
    A["Running Raspberry Pi Kernel"]
    B["Matching Raspberry Pi Kernel Source"]
    C["Original Kernel Configuration"]
    D["Enable DWARF and BTF<br/>Build Configuration"]
    E["Build vmlinux"]
    F["Extract .BTF Section"]
    G["Validate BTF Types"]
    H["Install External BTF File"]
    I["Cilium Agent"]
    J["Kubernetes ARM64 Worker"]

    A --> C
    B --> D
    C --> D
    D --> E
    E --> F
    F --> G
    G --> H
    H -.->|Available to userspace| I
    A --> I
    I --> J

    style A fill:#aed6f1,color:#000
    style H fill:#d5f5e3,color:#000
    style J fill:#f5b7b1,color:#000
```

The procedure builds a separate vmlinux ELF file
to obtain BTF metadata.

It does not install a replacement kernel, overwrite
the boot image or install newly compiled kernel modules.

The external BTF file is available to compatible
userspace software.

It does not enable native kernel BTF functionality
or create `/sys/kernel/btf/vmlinux`.

Successful parsing of the external file does not
independently prove that a particular application
has consumed it.

### 11.5 Install Build Dependencies

Run on the Raspberry Pi.

```bash
sudo apt-get update

sudo apt-get install -y \
  build-essential \
  bc \
  bison \
  flex \
  libssl-dev \
  libelf-dev \
  libncurses-dev \
  dwarves \
  pahole \
  dpkg-dev \
  libarchive-tools \
  binutils \
  curl \
  xz-utils \
  rsync \
  python3
```

Verify the build environment.

```bash
gcc --version

make --version

pahole --version

objcopy --version

dpkg-source --version

df -h /

free -h
```

The validated environment used GCC 12.2 and
pahole 1.24.

### 11.6 Download Matching Raspberry Pi Kernel Sources

Create an independent build workspace outside the
Git repository.

```bash
mkdir -p "$HOME/Work/rpi-kernel-btf"

cd "$HOME/Work/rpi-kernel-btf"
```

The following download procedure is specific to the
validated 6.12.109 kernel.

```bash
(
  set -eu

  test "$(uname -r)" = "6.12.109+rpt-rpi-v8"

  cd "$HOME/Work/rpi-kernel-btf"

  url="https://archive.raspberrypi.com/debian/pool/main/l/linux"

  curl -fL --retry 3 \
    "$url/linux_6.12.109-1+rpt1.dsc" \
    -o linux_6.12.109-1+rpt1.dsc

  curl -fL --retry 3 \
    "$url/linux_6.12.109.orig.tar.xz" \
    -o linux_6.12.109.orig.tar.xz

  curl -fL --retry 3 \
    "$url/linux_6.12.109-1+rpt1.debian.tar.xz" \
    -o linux_6.12.109-1+rpt1.debian.tar.xz

  sha256sum -c <<'SHA'
5484e552a334e15019f4aeba89e5b58f04651cf2f4e24e04de9f152f1c38e3fa  linux_6.12.109.orig.tar.xz
f76fe2eb4713ded76eb40d4061de21ddd65392648562f63db71a5773cede80a8  linux_6.12.109-1+rpt1.debian.tar.xz
SHA

  ls -lh
)
```

The recorded SHA256 values correspond to the source
archives used in the original experiment.

The original build encountered a missing maintainer
public key during DSC signature verification.

The archive checksums were validated, but independent
authentication of the historical DSC signature remained
unresolved.

For a new deployment, obtain authenticated source
metadata from a trusted package repository or archive
before building.

### 11.7 Extract Kernel Sources and Debian Patches

```bash
cd "$HOME/Work/rpi-kernel-btf"

nice -n 15 ionice -c 3 \
  dpkg-source -x \
  linux_6.12.109-1+rpt1.dsc \
  linux-6.12.109
```

The extraction process applies Debian and Raspberry Pi
specific patches, including the Raspberry Pi kernel patch.

Verify the extracted directory.

```bash
cd "$HOME/Work/rpi-kernel-btf/linux-6.12.109"

ls -lh Makefile

ls -lh scripts/config

df -h .
```

### 11.8 Prepare the Kernel Build Configuration

Copy the configuration of the running kernel.

```bash
cd "$HOME/Work/rpi-kernel-btf/linux-6.12.109"

cp "/boot/config-$(uname -r)" .config

cp .config .config.original
```

Enable DWARF4 and BTF metadata generation.

```bash
./scripts/config \
  --disable DEBUG_INFO_NONE \
  --enable DEBUG_INFO_DWARF4 \
  --disable DEBUG_INFO_REDUCED \
  --disable DEBUG_INFO_SPLIT \
  --enable DEBUG_INFO_BTF

make olddefconfig
```

Verify the resulting configuration.

```bash
grep -E 'CONFIG_(DEBUG_INFO|PAHOLE_VERSION|ARM64_4K_PAGES)' \
  .config

./scripts/diffconfig .config.original .config
```

Expected configuration includes:

```text
CONFIG_PAHOLE_VERSION=124
CONFIG_ARM64_4K_PAGES=y
CONFIG_DEBUG_INFO=y
CONFIG_DEBUG_INFO_DWARF4=y
CONFIG_DEBUG_INFO_BTF=y
CONFIG_DEBUG_INFO_BTF_MODULES=y
```

Inspect certificate-related settings.

```bash
grep -E '^CONFIG_(SYSTEM_TRUSTED_KEYS|SYSTEM_REVOCATION_KEYS|MODULE_SIG_KEY)=' \
  .config
```

Review configuration changes before starting the build.

### 11.9 Build vmlinux

The Raspberry Pi was simultaneously serving existing
Docker workloads and WireGuard traffic.

A single build job with reduced CPU and I/O priority
was used to limit contention.

```bash
cd "$HOME/Work/rpi-kernel-btf/linux-6.12.109"

nohup nice -n 15 ionice -c 3 \
  make -j1 vmlinux \
  > ../btf-build.log 2>&1 </dev/null &

echo "$!" > ../btf-build.pid

echo "Build PID: $!"
```

Monitor the build.

```bash
cd "$HOME/Work/rpi-kernel-btf"

watch -n 30 '
  echo "=== Build Process ==="

  ps -p "$(cat btf-build.pid)" \
    -o pid,etime,stat,cmd

  echo "=== Build Progress ==="

  tail -n 8 btf-build.log

  echo "=== Disk Space ==="

  df -h /

  echo "=== Memory ==="

  free -h

  echo "=== CPU Temperature ==="

  vcgencmd measure_temp

  echo "=== Throttling ==="

  vcgencmd get_throttled
'
```

The recorded build completed in approximately
70 minutes.

Observed build results:

| Item | Result |
|---|---|
| Parallel build jobs | 1 |
| Build duration | Approximately 70 minutes |
| vmlinux size | 362 MB |
| System.map size | 4.2 MB |
| Complete build workspace | Approximately 4.6 GB |
| Observed throttling | 0x0 |

Build duration and storage consumption depend on
the kernel configuration and system load.

### 11.10 Verify the Generated Kernel ELF File

```bash
cd "$HOME/Work/rpi-kernel-btf/linux-6.12.109"

tail -n 15 ../btf-build.log

ls -lh vmlinux System.map

readelf -SW vmlinux | grep '\.BTF'

uname -r
```

The validated build produced both BTF sections.

```text
.BTF
.BTF_ids
```

The final build log included:

```text
LD      vmlinux
BTFIDS  vmlinux
NM      System.map
SORTTAB vmlinux
```

Do not execute kernel installation commands.

The generated ELF file is used only for metadata
extraction.

### 11.11 Extract the External BTF File

```bash
(
  set -eu

  cd "$HOME/Work/rpi-kernel-btf/linux-6.12.109"

  btf="../vmlinux-$(uname -r).btf"

  test ! -e "$btf"

  objcopy -O binary \
    --only-section=.BTF \
    vmlinux "$btf"

  test -s "$btf"

  ls -lh "$btf"

  stat -c '%n %s bytes' "$btf"

  od -An -tx1 -N24 "$btf"

  sha256sum "$btf"
)
```

Recorded output from the validated build:

```text
File: vmlinux-6.12.109+rpt-rpi-v8.btf
Size: 5056996 bytes
SHA256: 20fa76c23e891d4048f9a9f07483567deb3cc8a308566eb02459116f8b861dd4
```

The recorded hash identifies the original artifact.
A new build may produce a different hash.

### 11.12 Validate BTF Data Structures

```bash
(
  set -eu

  cd "$HOME/Work/rpi-kernel-btf"

  btf="vmlinux-$(uname -r).btf"

  for type in task_struct sk_buff net_device bpf_map; do

      echo "========== $type =========="

      pahole -F btf -C "$type" "$btf" >/dev/null

      echo "$type: PASS"

  done

  pahole -F btf -C sk_buff "$btf" |
    head -n 20
)
```

Validated results:

```text
task_struct: PASS
sk_buff: PASS
net_device: PASS
bpf_map: PASS
```

Type parsing confirms that the external BTF file
can be decoded.

The source version and kernel configuration must
also correspond to the target kernel.

### 11.13 Install External BTF

The external file is stored in the version-specific
kernel module directory.

The existing Cilium DaemonSet mounts `/lib/modules`
from the host.

```bash
(
  set -eu

  cd "$HOME/Work/rpi-kernel-btf"

  kernel=$(uname -r)

  src="vmlinux-${kernel}.btf"

  dst="/lib/modules/${kernel}/vmlinux-${kernel}"

  test -s "$src"

  test -d "/lib/modules/$kernel"

  pahole -F btf -C sk_buff "$src" >/dev/null

  if [ -e "$dst" ] || [ -L "$dst" ]; then
      echo "Target already exists: $dst"
      exit 1
  fi

  sudo install -o root -g root -m 0644 \
    "$src" "$dst"

  cmp "$src" "$dst"

  pahole -F btf -C sk_buff "$dst" >/dev/null

  ls -lh "$dst"

  sha256sum "$dst"

  echo "External BTF installation: PASS"
)
```

The validated installation path is:

```text
/lib/modules/6.12.109+rpt-rpi-v8/vmlinux-6.12.109+rpt-rpi-v8
```

This file persists across reboots using the same
kernel version.

A kernel upgrade requires a compatibility review
and potentially a new matching BTF build.

The experiment confirmed that Cilium operated
successfully with this host configuration. The exact
BTF lookup path used by the running agent was not
independently traced.

### 11.14 Enable Memory Cgroup Support

Inspect the current kernel boot configuration.

```bash
cat /boot/firmware/cmdline.txt

cat /proc/cmdline

cat /sys/fs/cgroup/cgroup.controllers
```

If the memory controller is already available,
skip the boot configuration change.

For the validated Raspberry Pi OS installation,
the following parameters were added.

```text
cgroup_memory=1 cgroup_enable=memory
```

Back up the original boot configuration before editing.

```bash
sudo bash <<'BASH'
set -eu

file=/boot/firmware/cmdline.txt

backup="$file.bak-$(date +%Y%m%d-%H%M%S)"

test -f "$file"

if grep -qw memory /sys/fs/cgroup/cgroup.controllers; then
    echo "Memory cgroup is already available."
    exit 0
fi

if [ "$(awk 'END {print NR}' "$file")" -ne 1 ]; then
    echo "Unexpected boot configuration."
    exit 1
fi

if grep -Eq 'cgroup_memory=|cgroup_enable=|cgroup_disable=' "$file"; then
    echo "Existing cgroup parameters require review."
    exit 1
fi

cp "$file" "$backup"

echo "Backup: $backup"

sed -i '1s/$/ cgroup_memory=1 cgroup_enable=memory/' "$file"

grep -q 'cgroup_memory=1 cgroup_enable=memory' "$file"

cat "$file"
BASH
```

### 11.15 Prepare for Raspberry Pi Reboot

The Raspberry Pi operates as the WireGuard hub.

Rebooting it temporarily interrupts communication
between remote Kubernetes nodes.

Schedule a maintenance window and ensure that
independent LAN access is available.

Verify existing services.

```bash
systemctl is-enabled docker

systemctl is-enabled wg-quick@wg-oai

sudo systemctl cat wg-quick@wg-oai --no-pager

cat /proc/sys/net/ipv4/ip_forward

sudo nft -c -f /etc/wireguard/oai-wg-guard.nft

sudo sh -n /etc/wireguard/oai-wg-forward.sh
```

Check Docker restart policies before rebooting.

```bash
sudo docker ps --format \
  'table {{.Names}}\t{{.Status}}'

sudo docker ps -q |
  xargs -r sudo docker inspect \
    --format '{{.Name}} {{.HostConfig.RestartPolicy.Name}}'
```

Existing Docker containers with restart policy `no`
require separate recovery procedures.

After reviewing the network and workload impact,
reboot the Raspberry Pi if the boot configuration
has changed.

```bash
sudo reboot
```

### 11.16 Post-Reboot Verification

Reconnect through the Raspberry Pi LAN address.

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@198.51.100.191
```

Verify the running kernel and memory controller.

```bash
uname -r

cat /proc/cmdline

cat /sys/fs/cgroup/cgroup.controllers

grep -qw memory /sys/fs/cgroup/cgroup.controllers &&
  echo "Memory cgroup: PASS"
```

Verify external BTF persistence.

```bash
btf="/lib/modules/$(uname -r)/vmlinux-$(uname -r)"

ls -lh "$btf"

sha256sum "$btf"

pahole -F btf -C sk_buff "$btf" >/dev/null &&
  echo "External BTF parsing: PASS"
```

Verify networking.

```bash
systemctl is-active docker

systemctl is-active wg-quick@wg-oai

ip -br -4 addr show dev wg-oai

cat /proc/sys/net/ipv4/ip_forward

sudo iptables -S DOCKER-USER | wc -l

sudo nft list chain inet oai_wg_guard input
```

Expected cgroup controllers include:

```text
cpuset cpu io memory pids
```

### 11.17 Join the Raspberry Pi to K3s

Complete the worker deployment procedure in Section 10.

The Raspberry Pi uses the following agent configuration.

```yaml
server: https://192.0.2.6:6443
token-file: /etc/rancher/k3s/agent-token
node-name: rpi5
node-ip: 192.0.2.1
```

Verify the agent.

```bash
systemctl is-enabled k3s-agent

systemctl is-active k3s-agent

sudo journalctl -u k3s-agent \
  -n 30 --no-pager
```

Verify registration from a control-plane node.

```bash
sudo k3s kubectl get nodes \
  -L kubernetes.io/arch

sudo k3s kubectl -n kube-system get pods \
  --field-selector spec.nodeName=rpi5 \
  -o wide
```

During initial registration, the Raspberry Pi reported
the following condition.

```text
NetworkPluginNotReady
cni plugin not initialized
```

The node subsequently became Ready after Cilium
initialization completed.

The original Cilium Envoy container continued to
experience a separate compatibility problem, described
in Section 12.

---

## 12. Raspberry Pi Cilium Envoy Adaptation

### 12.1 Problem Description

After the Raspberry Pi joined the cluster, the
Cilium agent became operational and the node
reported Ready.

However, the official Cilium Envoy container repeatedly
failed during startup.

Observed Pod status:

```text
NAME                    READY   STATUS
cilium-envoy-n27h6      0/1     CrashLoopBackOff
cilium-pqffm            1/1     Running
```

The Cilium agent reported six reachable nodes
and healthy internal controllers.

The failure was isolated to the Envoy process.

### 12.2 Collect Envoy Diagnostics

Run on a Kubernetes management machine.

During initial bootstrap, a control-plane node can
use the following helper.

```bash
k() {
    sudo k3s kubectl "$@"
}
```

After configuring the Raspberry Pi management client,
the helper can instead be defined as follows.

```bash
k() {
    K3S_CONFIG_FILE=/dev/null kubectl "$@"
}
```

Inspect the Raspberry Pi system Pods.

```bash
k -n kube-system get pods \
  --field-selector spec.nodeName=rpi5 \
  -o wide
```

Identify the original Envoy Pod.

```bash
envoy_pod=$(k -n kube-system get pods \
  -l k8s-app=cilium-envoy \
  --field-selector spec.nodeName=rpi5 \
  -o jsonpath='{.items[0].metadata.name}')

echo "$envoy_pod"
```

Inspect previous container logs.

```bash
k -n kube-system logs \
  "$envoy_pod" \
  --previous \
  --tail=50
```

Inspect startup events.

```bash
k -n kube-system describe pod "$envoy_pod"
```

### 12.3 Root Cause Analysis

The original Envoy logs included the following errors.

```text
MmapAligned() failed - unable to allocate with tag

TCMalloc assumes a 48-bit virtual address space size

FATAL ERROR: Out of memory trying to allocate
internal tcmalloc data
```

The Raspberry Pi still had approximately 7 GB of
available physical memory.

The diagnostic evidence indicated a virtual address
placement incompatibility between the Envoy allocator
and the Raspberry Pi kernel.

Inspect the running ARM64 address configuration.

Run on the Raspberry Pi.

```bash
grep -E 'CONFIG_(ARM64_VA_BITS|ARM64_PA_BITS|PGTABLE_LEVELS)' \
  "/boot/config-$(uname -r)"

getconf PAGESIZE

free -h
```

Compare installed Raspberry Pi kernel variants.

```bash
for file in /boot/config-*rpi-v8 /boot/config-*rpi-2712; do

    [ -f "$file" ] || continue

    echo "========== $file =========="

    grep -E '^CONFIG_(ARM64_VA_BITS|ARM64_PA_BITS|PGTABLE_LEVELS|ARM64_4K_PAGES|ARM64_16K_PAGES)' \
      "$file"
done
```

Observed kernel configurations:

| Kernel | Page Size | Virtual Address | Physical Address |
|---|---:|---:|---:|
| rpi-v8 | 4 KB | 39 bits | 48 bits |
| rpi-2712 | 16 KB | 47 bits | 48 bits |

The deployment retained the existing rpi-v8 kernel
and selected an ARM64 Envoy build that successfully
started in this environment.

### 12.4 Architecture of the Adaptation

```mermaid
flowchart TD
    C["Cilium v1.20.5"]

    C --> Agent["Cilium Agent DaemonSet"]
    C --> Official["Official Envoy DaemonSet"]
    C --> Custom["Raspberry Pi Envoy DaemonSet"]

    Agent --> All["All Six Linux Nodes"]

    Official --> AMD["AMD64 Node Selector"]
    Custom --> ARM["ARM64 and rpi5 Selector"]

    AMD --> A["p16v-vm"]
    AMD --> B["p16v-wsl"]
    AMD --> D["t480s-wsl"]
    AMD --> E["macbook-lima"]
    AMD --> F["asus-wsl"]

    ARM --> G["Raspberry Pi 5"]

    Official --> Image1["Official Cilium Envoy 1.39.6"]
    Custom --> Image2["Raspberry Pi Envoy 1.39.6"]

    style Agent fill:#aed6f1,color:#000
    style Official fill:#d5f5e3,color:#000
    style Custom fill:#f5b7b1,color:#000
    style G fill:#f5b7b1,color:#000
```

The solution separates Envoy scheduling by architecture.

| DaemonSet | Scheduling | Desired Pods |
|---|---|---:|
| cilium | All Linux nodes | 6 |
| cilium-envoy | AMD64 nodes | 5 |
| cilium-envoy-rpi5 | Raspberry Pi 5 | 1 |

The original Cilium agent remains deployed on
all six Kubernetes nodes.

### 12.5 Select the Raspberry Pi Envoy Image

The validated image was obtained from a third-party
Docker Hub repository.

| Property | Value |
|---|---|
| Repository | apetutschnig/rpi-cilium-envoy |
| Version | 1.39.6 |
| Architecture | arm64 |
| Operating system | Linux |
| Envoy source revision | dee711ff0e84b106edd0abcdd71961af1b870359 |

Validated image reference:

```text
docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2
```

The source revision reported by the binary matches
the revision in the original Envoy image tag.

The image is maintained by a third party.

Digest pinning identifies the selected image content.
It does not establish publisher trust or source
build provenance.

Review the image source and build process before
deploying it in a sensitive environment.

The Envoy DaemonSet uses host networking and elevated
network and system capabilities.

### 12.6 Validate the Alternative Image

Run on the Raspberry Pi.

```bash
image="docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"

sudo docker pull "$image"

sudo docker image inspect "$image" \
  --format '{{.Os}} {{.Architecture}} {{json .RepoDigests}}'
```

Verify the Envoy executable within an isolated container.

```bash
image="docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"

sudo docker run --rm \
  --network none \
  --read-only \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --user 65534:65534 \
  --memory 512m \
  --pids-limit 64 \
  --entrypoint /usr/bin/cilium-envoy \
  "$image" --version
```

Expected binary identification:

```text
dee711ff0e84b106edd0abcdd71961af1b870359/1.39.6
```

### 12.7 Standalone Envoy Startup Test

The following test uses an isolated network namespace,
a read-only filesystem and a temporary configuration.

It verifies that the Envoy process can initialize
on the Raspberry Pi kernel.

```bash
image="docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"

sudo docker run --rm -i \
  --network none \
  --read-only \
  --tmpfs /tmp:rw,nosuid,nodev,size=32m \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  --user 65534:65534 \
  --memory 512m \
  --pids-limit 64 \
  --entrypoint /bin/bash \
  "$image" -s <<'BASH'
set -eu

cat > /tmp/envoy.yaml <<'YAML'
node:
  id: rpi5-test
  cluster: rpi5-test

admin:
  address:
    socket_address:
      address: 127.0.0.1
      port_value: 9901

static_resources:
  listeners: []
  clusters: []
YAML

cilium-envoy \
  --mode validate \
  -c /tmp/envoy.yaml \
  --disable-hot-restart

cilium-envoy \
  -c /tmp/envoy.yaml \
  --disable-hot-restart \
  --concurrency 2 \
  --log-level warning \
  > /tmp/envoy.log 2>&1 &

pid=$!

trap 'kill "$pid" 2>/dev/null || true' EXIT

sleep 5

kill -0 "$pid"

exec 3<>/dev/tcp/127.0.0.1/9901

printf 'GET /ready HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' >&3

response=$(cat <&3)

printf '%s\n' "$response"

grep -Fq 'HTTP/1.1 200 OK' <<< "$response"

grep -Fq 'LIVE' <<< "$response"

echo "Envoy standalone health check: PASS"
BASH
```

Recorded health response:

```text
HTTP/1.1 200 OK
LIVE
```

### 12.8 Import the Image into K3s containerd

Docker and K3s containerd use separate image stores.

Pull the validated image into the K3s runtime.

```bash
image="docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"

sudo k3s crictl pull "$image"

sudo k3s crictl images |
  grep -E 'IMAGE|cilium|envoy'
```

Verify the image digest.

```bash
image="docker.io/apetutschnig/rpi-cilium-envoy@sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"

sudo k3s crictl inspecti "$image" |
python3 -c '
import json
import sys

status = json.load(sys.stdin)["status"]

print("Image ID:", status.get("id"))
print("Repo Digests:", status.get("repoDigests"))
print("Size:", status.get("size"))
'
```

### 12.9 Back Up the Existing Envoy Deployment

Run on the Kubernetes management machine with the
kubectl helper defined in Section 12.2.

Use the same shell for the following deployment steps.

```bash
backup="$HOME/oai-k3s-backup/cilium-envoy-$(date +%Y%m%d-%H%M%S)"

mkdir -p "$backup"

chmod 700 "$backup"

cd "$backup"

k -n kube-system get ds cilium-envoy \
  -o json > cilium-envoy.json

k -n kube-system get ds cilium-envoy \
  -o yaml > cilium-envoy.yaml

k -n kube-system get cm cilium-envoy-config \
  -o yaml > cilium-envoy-config.yaml

k -n kube-system get pods \
  -l k8s-app=cilium-envoy \
  -o custom-columns='NAME:.metadata.name,NODE:.spec.nodeName,UID:.metadata.uid,RESTARTS:.status.containerStatuses[0].restartCount' \
  > envoy-pods-before.txt

cat envoy-pods-before.txt

ls -lh
```

The original backup was created on t480s-wsl at:

```text
/home/developer/oai-k3s-backup/cilium-envoy-20261212-215526
```

The original DaemonSet is managed by Helm.

Retain its configuration and scheduling policy for
future maintenance and recovery.

### 12.10 Generate the Raspberry Pi Envoy DaemonSet

The new DaemonSet inherits the validated upstream
configuration, including:

- Service account.
- Envoy startup command.
- Bootstrap configuration.
- Readiness and liveness probes.
- Host network configuration.
- BPF filesystem mounts.
- Envoy socket mounts.
- Security context.

The following Python code generates the custom
DaemonSet from the exported official DaemonSet.

Run from the backup directory.

```bash
python3 - <<'PYTHON'
import json
from pathlib import Path

source = Path("cilium-envoy.json")
output = Path("cilium-envoy-rpi5.json")

if output.exists() or output.is_symlink():
    raise SystemExit("Output already exists.")

ds = json.loads(source.read_text())

if ds["metadata"]["name"] != "cilium-envoy":
    raise SystemExit("Unexpected source DaemonSet.")

name = "cilium-envoy-rpi5"

image = (
    "docker.io/apetutschnig/rpi-cilium-envoy@"
    "sha256:b1636171f71ccf083183a6ac4667519c691688de7c3d5f3b08b57a34903036b2"
)

ds.pop("status", None)

ds["metadata"] = {
    "name": name,
    "namespace": "kube-system",
    "labels": {
        "app.kubernetes.io/name": name,
        "app.kubernetes.io/part-of": "cilium",
        "k8s-app": name,
    },
}

spec = ds["spec"]

template = spec["template"]

pod = template["spec"]

spec["selector"] = {
    "matchLabels": {
        "k8s-app": name
    }
}

template["metadata"]["labels"] = {
    "app.kubernetes.io/name": name,
    "app.kubernetes.io/part-of": "cilium",
    "k8s-app": name,
    "name": name,
}

pod["nodeSelector"] = {
    "kubernetes.io/os": "linux",
    "kubernetes.io/arch": "arm64",
    "kubernetes.io/hostname": "rpi5",
}

containers = pod["containers"]

if len(containers) != 1:
    raise SystemExit("Unexpected container count.")

if containers[0]["name"] != "cilium-envoy":
    raise SystemExit("Unexpected container name.")

containers[0]["image"] = image
containers[0]["imagePullPolicy"] = "IfNotPresent"

spec["updateStrategy"] = {
    "type": "RollingUpdate",
    "rollingUpdate": {
        "maxUnavailable": 1,
        "maxSurge": 0,
    },
}

with output.open("x") as file:
    file.write(json.dumps(ds, indent=2) + "\n")

print("Generated:", output)
print("Node selector:", pod["nodeSelector"])
print("Image:", image)
PYTHON
```

Validate the generated manifest without creating it.

```bash
k create \
  --dry-run=server \
  -f cilium-envoy-rpi5.json
```

### 12.11 Restrict the Official Envoy DaemonSet to AMD64

The original DaemonSet is restricted to AMD64 nodes.

The OnDelete strategy preserves existing AMD64 Envoy
Pods during the scheduling-policy change.

Generate a guarded JSON patch using the actual UID
and generation of the backed-up DaemonSet.

```bash
python3 - <<'PYTHON'
import json
from pathlib import Path

source = Path("cilium-envoy.json")

ds = json.loads(source.read_text())

metadata = ds["metadata"]

selector = ds["spec"]["template"]["spec"]["nodeSelector"]

if "kubernetes.io/arch" in selector:
    raise SystemExit("Architecture selector already exists.")

patch = [
    {
        "op": "test",
        "path": "/metadata/uid",
        "value": metadata["uid"],
    },
    {
        "op": "test",
        "path": "/metadata/generation",
        "value": metadata["generation"],
    },
    {
        "op": "replace",
        "path": "/spec/updateStrategy",
        "value": {
            "type": "OnDelete"
        },
    },
    {
        "op": "add",
        "path": "/spec/template/spec/nodeSelector/kubernetes.io~1arch",
        "value": "amd64",
    },
]

with Path("envoy-amd64-patch.json").open("x") as file:
    file.write(json.dumps(patch, indent=2) + "\n")

print("Generated envoy-amd64-patch.json")
PYTHON
```

Perform server-side validation.

```bash
k -n kube-system patch ds cilium-envoy \
  --type=json \
  --patch-file=envoy-amd64-patch.json \
  --dry-run=server
```

Review the change before applying it.

The modification removes the official Envoy Pod
from the Raspberry Pi.

```bash
k -n kube-system patch ds cilium-envoy \
  --type=json \
  --patch-file=envoy-amd64-patch.json
```

Verify the updated DaemonSet.

```bash
k -n kube-system get ds cilium-envoy

k -n kube-system get ds cilium-envoy \
  -o jsonpath='{.spec.updateStrategy}'

echo
```

Compare existing AMD64 Pod identities.

```bash
k -n kube-system get pods \
  -l k8s-app=cilium-envoy \
  -o custom-columns='NAME:.metadata.name,NODE:.spec.nodeName,UID:.metadata.uid,RESTARTS:.status.containerStatuses[0].restartCount' \
  > envoy-pods-after.txt

diff -u \
  <(grep -v rpi5 envoy-pods-before.txt | sort) \
  <(grep -v rpi5 envoy-pods-after.txt | sort)
```

During validation, all five existing AMD64 Envoy
Pods retained their original UIDs.

### 12.12 Deploy the Raspberry Pi Envoy DaemonSet

Confirm that the original Envoy Pod has been removed
from the Raspberry Pi.

```bash
k -n kube-system get pods \
  --field-selector spec.nodeName=rpi5 \
  -o wide
```

Deploy the generated ARM64 manifest.

```bash
k create -f cilium-envoy-rpi5.json
```

Wait for the new DaemonSet.

```bash
k -n kube-system rollout status \
  daemonset/cilium-envoy-rpi5 \
  --timeout=300s
```

Inspect the new Pod.

```bash
k -n kube-system get pods \
  -l k8s-app=cilium-envoy-rpi5 \
  -o wide

k -n kube-system logs \
  daemonset/cilium-envoy-rpi5 \
  --tail=50
```

### 12.13 Verify the Complete Cilium Deployment

```bash
k -n kube-system get ds |
  grep -E 'NAME|cilium'

k -n kube-system get pods -o wide |
  grep cilium

k get nodes -L kubernetes.io/arch
```

Validated DaemonSet availability:

```text
NAME                    DESIRED   CURRENT   READY   AVAILABLE
cilium                  6         6         6       6
cilium-envoy            5         5         5       5
cilium-envoy-rpi5       1         1         1       1
```

The AMD64 DaemonSet initially reported zero updated
Pods because the OnDelete policy preserved the existing
Pods after the template change.

The five AMD64 Envoy Pods remained available.

### 12.14 Verify Raspberry Pi Cilium Agent

```bash
pod=$(k -n kube-system get pods \
  -l k8s-app=cilium \
  --field-selector spec.nodeName=rpi5 \
  -o jsonpath='{.items[0].metadata.name}')

k -n kube-system exec \
  "$pod" -c cilium-agent -- \
  cilium-dbg status
```

The validated Cilium agent reported:

```text
Kubernetes: Ok
KubeProxyReplacement: False
Cilium: Ok
Cilium health daemon: Ok
Routing: Network: Tunnel [vxlan]
Attach Mode: TCX
Device Mode: veth
Controller Status: 18/18 healthy
Hubble: Ok
Cluster health: 6/6 reachable
```

### 12.15 Validation Summary

| Test | Result |
|---|---|
| Raspberry Pi kernel retained | PASS |
| External BTF generation | PASS |
| External BTF parsing | PASS |
| Memory cgroup activation | PASS |
| K3s agent registration | PASS |
| ARM64 Kubernetes scheduling | PASS |
| Cilium agent initialization | PASS |
| Alternative Envoy standalone health | PASS |
| Raspberry Pi Envoy readiness | PASS |
| Existing AMD64 Envoy Pods preserved | PASS |
| Cross-architecture HTTP | 50/50 PASS |
| Cross-architecture file integrity | 10/10 PASS |
| Internal DNS resolution | PASS |
| External DNS resolution | PASS |

The cross-architecture tests verified ordinary Pod
communication and data integrity.

Additional Layer 7 policy and Envoy traffic-redirection
tests are required before claiming complete application
proxy functionality.

### 12.16 Upgrade and Maintenance Considerations

The current adaptation introduces a separately managed
ARM64 Envoy DaemonSet.

Before upgrading Cilium:

1. Back up the current Helm configuration.
2. Back up both Envoy DaemonSets.
3. Verify the ARM64 image version and source revision.
4. Review new upstream Envoy configuration and mounts.
5. Preserve the AMD64 scheduling restriction.
6. Review the OnDelete update strategy.
7. Validate the Raspberry Pi Envoy image independently.
8. Repeat the cross-architecture network tests.

A Helm upgrade may overwrite manual changes to the
official Envoy DaemonSet.

The ARM64 DaemonSet does not automatically inherit
future upstream template changes.

An additional ARM64 node requires its own compatibility
assessment because the current ARM64 selector explicitly
targets rpi5.

The existing external BTF file is tied to the recorded
kernel version.

Keep the original kernel build workspace and BTF backup
until an updated kernel has been independently validated.

---

<!-- OAI-K3S-README-PART-3A-END -->


## 13. Raspberry Pi Management Client

### 13.1 Management Architecture

The Raspberry Pi is the primary development and
management environment for the OAI-Pi K3s project.

The management workflow supports:

- Kubernetes cluster administration.
- Application deployment.
- Kubernetes manifest development.
- Python and Bash automation.
- Network and GPU validation.
- GitLab source code management.
- OAI and OCUDU experimental development.

Kubernetes management commands can be executed directly
on the Raspberry Pi without opening an SSH session to
a control-plane node for every operation.

### 13.2 Verify the Installed Kubernetes Client

The K3s agent installation provides a kubectl-compatible
client through the K3s executable.

Run on the Raspberry Pi.

```bash
command -v kubectl

ls -lh /usr/local/bin/kubectl

K3S_CONFIG_FILE=/dev/null kubectl version --client

k3s --version
```

Validated client version:

```text
Client Version: v1.36.7+k3s1
Kustomize Version: v5.8.1
```

### 13.3 Configure Kubernetes Credentials

The laboratory management client uses the kubeconfig
from the initial K3s server.

The Kubernetes API endpoint is changed from localhost
to the WireGuard address of the server.

| Parameter | Value |
|---|---|
| Management node | rpi5 |
| API server | p16v-vm |
| API endpoint | https://192.0.2.5:6443 |
| Kubeconfig | ~/.kube/config |
| Directory permissions | 0700 |
| File permissions | 0600 |

The server kubeconfig provides administrative privileges.

For a shared deployment, provision a dedicated identity
with the minimum required Kubernetes RBAC permissions.

The following procedure reproduces the administrative
configuration used in the isolated laboratory.

Verify the SSH host identity before transferring the
credential.

```bash
# Replace "develop" with your actual SSH username.
(
  set -euo pipefail

  umask 077

  mkdir -p "$HOME/.kube"

  chmod 700 "$HOME/.kube"

  target="$HOME/.kube/config"

  if [ -e "$target" ] || [ -L "$target" ]; then
      echo "Existing kubeconfig detected."
      exit 1
  fi

  tmp=$(mktemp "$HOME/.kube/config.XXXXXX")

  trap 'rm -f "$tmp"; unset server_password' EXIT

  read -rsp "Remote server sudo password: " server_password
  echo

  printf '%s\n' "$server_password" |
    ssh -T -o ConnectTimeout=10 developer@192.0.2.5 \
      'sudo -S -p "" cat /etc/rancher/k3s/k3s.yaml' \
      > "$tmp"

  unset server_password

  sed -i \
    's|https://127.0.0.1:6443|https://192.0.2.5:6443|g' \
    "$tmp"

  grep -Fq 'server: https://192.0.2.5:6443' "$tmp"

  chmod 600 "$tmp"

  K3S_CONFIG_FILE=/dev/null \
    /usr/local/bin/kubectl \
    --kubeconfig="$tmp" \
    --request-timeout=15s \
    get nodes -o wide

  ln "$tmp" "$target"

  echo "Kubeconfig installed successfully."

  ls -lh "$target"
)
```

Do not store the kubeconfig inside the repository.

The copied kubeconfig contains embedded client
credentials. Refresh it when the corresponding
server credentials are renewed or rotated.

### 13.4 Configure the Interactive Bash Environment

The Raspberry Pi runs a K3s agent and uses the same
K3s binary for kubectl.

The following wrapper prevents the interactive client
from attempting to read the privileged agent configuration.

The override applies only to kubectl invocations.

```bash
(
  set -eu

  file="$HOME/.bashrc"

  backup="$file.bak-$(date +%Y%m%d-%H%M%S)"

  cp -p "$file" "$backup"

  if ! grep -Fq '# OAI-PI K3s Client' "$file"; then

    cat >> "$file" <<'BASHRC'

# OAI-PI K3s Client
export KUBECONFIG="$HOME/.kube/config"

kubectl() {
    K3S_CONFIG_FILE=/dev/null /usr/local/bin/kubectl "$@"
}
BASHRC

  fi

  bash -n "$file"

  echo "Backup: $backup"
)
```

Reload the shell configuration.

```bash
unset K3S_CONFIG_FILE

source "$HOME/.bashrc"
```

Verify a new interactive Bash session.

```bash
env -u KUBECONFIG -u K3S_CONFIG_FILE bash -ic '
  echo "KUBECONFIG=$KUBECONFIG"

  kubectl version --client

  kubectl config current-context

  kubectl get nodes

  kubectl top nodes
'
```

### 13.5 Kubernetes Access from Automation Scripts

Non-interactive Bash scripts should explicitly configure
their Kubernetes client environment.

The following example can be used as a script template.

```bash
#!/usr/bin/env bash

set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"

k() {
    K3S_CONFIG_FILE=/dev/null kubectl "$@"
}

k config current-context

k --request-timeout=10s get --raw=/readyz

echo

k get nodes -o wide
```

### 13.6 Daily Kubernetes Management Commands

Check the cluster endpoint.

```bash
kubectl cluster-info
```

List nodes and architectures.

```bash
kubectl get nodes -o wide

kubectl get nodes \
  -L kubernetes.io/arch,GPU-Node,ARM-Node
```

Inspect resource utilization.

```bash
kubectl top nodes

kubectl top pods -A
```

List all running applications.

```bash
kubectl get pods -A -o wide

kubectl get deployments -A

kubectl get daemonsets -A

kubectl get services -A
```

Inspect cluster events.

```bash
kubectl get events -A \
  --sort-by=.metadata.creationTimestamp |
  tail -n 50
```

---

## 14. Heterogeneous Node Scheduling

### 14.1 Scheduling Strategy

The OAI-Pi cluster combines different processor
architectures and hardware capabilities.

Kubernetes labels allow applications to select
appropriate computing resources.

| Node | Architecture | Custom Label |
|---|---|---|
| p16v-vm | amd64 | None |
| p16v-wsl | amd64 | GPU-Node=true |
| t480s-wsl | amd64 | None |
| macbook-lima | amd64 | None |
| asus-wsl | amd64 | None |
| rpi5 | arm64 | ARM-Node=true |

The custom labels are case-sensitive.

### 14.2 Configure Node Labels

Run on the Raspberry Pi management machine.

```bash
kubectl label node p16v-wsl GPU-Node=true

kubectl label node rpi5 ARM-Node=true
```

Verify the resulting configuration.

```bash
kubectl get nodes \
  -L kubernetes.io/arch,GPU-Node,ARM-Node
```

Select GPU workers.

```bash
kubectl get nodes -l GPU-Node=true
```

Select ARM workers.

```bash
kubectl get nodes -l ARM-Node=true
```

Select all AMD64 nodes.

```bash
kubectl get nodes -l kubernetes.io/arch=amd64
```

### 14.3 GPU Node Scheduling Template

The following node selector places an application
on a labeled GPU worker.

```yaml
spec:
  nodeSelector:
    GPU-Node: "true"
```

For an application requiring actual NVIDIA GPU access,
also specify the NVIDIA RuntimeClass and GPU resource.

```yaml
spec:
  runtimeClassName: nvidia
  nodeSelector:
    GPU-Node: "true"
  containers:
    - name: cuda-vectoradd
      image: nvcr.io/nvidia/k8s/cuda-sample:vectoradd-cuda12.5.0-ubuntu22.04
      resources:
        limits:
          nvidia.com/gpu: 1
```

The complete runnable CUDA manifest is provided in
[cuda-vectoradd-test.yaml](infrastructure/nvidia/cuda-vectoradd-test.yaml).

### 14.4 ARM64 Scheduling Template

Select the ARM64 Raspberry Pi worker.

```yaml
spec:
  nodeSelector:
    ARM-Node: "true"
    kubernetes.io/arch: arm64
```

For a portable application targeting any ARM64 worker,
use the standard architecture label.

```yaml
spec:
  nodeSelector:
    kubernetes.io/arch: arm64
```

Container images must support the selected architecture.

### 14.5 Validate Custom Node Scheduling

Create two independent test Pods.

The GPU scheduling test checks node placement only.
It does not request a GPU device.

```bash
kubectl -n default run gpu-schedule-test \
  --image=busybox:1.37 \
  --restart=Never \
  --overrides='{"spec":{"nodeSelector":{"GPU-Node":"true"}}}' \
  --command -- sleep 300
```

```bash
kubectl -n default run arm-schedule-test \
  --image=busybox:1.37 \
  --restart=Never \
  --overrides='{"spec":{"nodeSelector":{"ARM-Node":"true"}}}' \
  --command -- sleep 300
```

Wait for both Pods.

```bash
kubectl -n default wait \
  --for=condition=Ready \
  pod/gpu-schedule-test \
  pod/arm-schedule-test \
  --timeout=180s
```

Verify scheduling.

```bash
kubectl -n default get pods \
  gpu-schedule-test arm-schedule-test \
  -o wide
```

Check the container architecture.

```bash
kubectl -n default exec gpu-schedule-test -- uname -m

kubectl -n default exec arm-schedule-test -- uname -m
```

Recorded results:

| Test Pod | Scheduled Node | Architecture | Result |
|---|---|---|---|
| gpu-schedule-test | p16v-wsl | x86_64 | PASS |
| arm-schedule-test | rpi5 | aarch64 | PASS |

Remove the test Pods after validation.

```bash
kubectl -n default delete pod \
  gpu-schedule-test \
  arm-schedule-test \
  --ignore-not-found
```

---

## 15. NVIDIA GPU Integration

### 15.1 Overview

The P16v WSL2 environment provides NVIDIA GPU resources
to the Kubernetes cluster.

The deployment uses the NVIDIA Container Toolkit,
K3s containerd, NVIDIA RuntimeClass and the NVIDIA
Kubernetes Device Plugin.

The detailed installation guide and executable scripts
are maintained in the dedicated NVIDIA directory.

See [NVIDIA GPU Support for K3s](infrastructure/nvidia/README.md).

### 15.2 Deployment Components

| Component | Configuration |
|---|---|
| GPU worker | p16v-wsl |
| GPU | NVIDIA RTX 2000 Ada Laptop GPU |
| GPU memory | 8 GB |
| NVIDIA Container Toolkit | 1.20.2-1 |
| NVIDIA Device Plugin | v0.20.2 |
| Namespace | nvidia-device-plugin |
| RuntimeClass | nvidia |
| Resource | nvidia.com/gpu |
| GPU capacity | 1 |
| Deployment method | K3s Helm Controller |

### 15.3 Deployment Files

| File | Purpose |
|---|---|
| [install.sh](infrastructure/nvidia/install.sh) | Automated installation |
| [verify.sh](infrastructure/nvidia/verify.sh) | GPU registration verification |
| [test-cuda.sh](infrastructure/nvidia/test-cuda.sh) | CUDA computation validation |
| [nvidia-device-plugin.yaml](infrastructure/nvidia/nvidia-device-plugin.yaml) | HelmChart deployment |
| [cuda-vectoradd-test.yaml](infrastructure/nvidia/cuda-vectoradd-test.yaml) | CUDA test Pod |

### 15.4 Automated Deployment

Complete the GPU worker prerequisites in the dedicated
NVIDIA guide before deploying the plugin.

```bash
cd "$HOME/Work/oai-5gc-pi-review/k3s/infrastructure/nvidia"

./install.sh --dry-run
```

For initial installation or an intentional update:

```bash
./install.sh --apply
```

Verify GPU registration.

```bash
./verify.sh
```

Execute a real GPU computation test when the GPU
is available.

```bash
./test-cuda.sh
```

### 15.5 GPU Resource Inspection

```bash
kubectl -n nvidia-device-plugin get ds,pods -o wide

kubectl get runtimeclass nvidia
```

```bash
kubectl get nodes \
  -o custom-columns='NAME:.metadata.name,ARCH:.status.nodeInfo.architecture,GPU-CAPACITY:.status.capacity.nvidia\.com/gpu,GPU-ALLOCATABLE:.status.allocatable.nvidia\.com/gpu'
```

Inspect allocated resources.

```bash
kubectl describe node p16v-wsl |
  grep -A 15 'Allocated resources:'
```

### 15.6 Validated CUDA Computation

The CUDA VectorAdd workload successfully executed
on the P16v GPU worker.

```text
[Vector addition of 50000 elements]
Copy input data from the host memory to the CUDA device
CUDA kernel launch with 196 blocks of 256 threads
Copy output data from the CUDA device to the host memory
Test PASSED
Done
```

```text
GPU Node: p16v-wsl
Pod Phase: Succeeded
Elapsed Time: 12 seconds
CUDA VectorAdd Test: PASS
```

The current configuration exposes one exclusive GPU
resource to Kubernetes.

GPU sharing and concurrent GPU workload strategies
remain future research topics.

---

## 16. Network and Cluster Validation

### 16.1 Validation Objectives

The network validation covers:

- Kubernetes node readiness.
- Cilium DaemonSet availability.
- AMD64 and ARM64 container execution.
- Bidirectional Pod communication.
- Kubernetes internal DNS.
- External DNS resolution.
- Cross-node file integrity.
- GPU and ARM scheduling.

The following tests run from the Raspberry Pi
management environment.

The test scripts use the existing management kubeconfig.

### 16.2 Verify Cluster Readiness

```bash
kubectl get nodes \
  -L kubernetes.io/arch,GPU-Node,ARM-Node

kubectl get pods -A -o wide

kubectl -n kube-system get ds

kubectl top nodes
```

Wait for all registered nodes to become Ready.

```bash
kubectl wait \
  --for=condition=Ready \
  nodes --all \
  --timeout=300s
```

### 16.3 Create Network Test Pods

Create one BusyBox HTTP server on each Kubernetes node.

The BusyBox image supports both AMD64 and ARM64.

The following workflow uses a dedicated test namespace
to isolate temporary resources.

Run the commands in Sections 16.3 through 16.8
in the same Bash session.

```bash
export TEST_NS="oai-net-test-$(date +%s)"

kubectl create namespace "$TEST_NS"
```

Create the test Pods.

```bash
(
  set -euo pipefail

  : "${TEST_NS:?Missing test namespace}"

  nodes=(
    p16v-vm
    p16v-wsl
    t480s-wsl
    macbook-lima
    asus-wsl
    rpi5
  )

  for node in "${nodes[@]}"; do

      echo "=== Creating net-test-$node ==="

      kubectl -n "$TEST_NS" run "net-test-$node" \
        --image=docker.io/library/busybox:1.37 \
        --restart=Never \
        --labels="app=oai-network-test" \
        --overrides="{\"spec\":{\"nodeSelector\":{\"kubernetes.io/hostname\":\"$node\"}}}" \
        --command -- sh -c \
        "echo '$node-http-ok' > /tmp/index.html; exec httpd -f -p 8080 -h /tmp"

  done

  kubectl -n "$TEST_NS" wait \
    --for=condition=Ready pod \
    -l app=oai-network-test \
    --timeout=180s

  kubectl -n "$TEST_NS" get pods -o wide
)
```

### 16.4 Verify Container Architecture

```bash
for node in p16v-vm p16v-wsl t480s-wsl macbook-lima asus-wsl rpi5; do

    printf '%-16s ' "$node"

    kubectl -n "$TEST_NS" exec \
      "net-test-$node" -- uname -m

done
```

Validated architecture results:

```text
p16v-vm          x86_64
p16v-wsl         x86_64
t480s-wsl        x86_64
macbook-lima     x86_64
asus-wsl         x86_64
rpi5             aarch64
```

### 16.5 Bidirectional HTTP Connectivity Test

The following reusable test executes five rounds
of communication between all six nodes.

Each round contains 30 directed connections.

A complete run contains 150 HTTP requests.

The script validates HTTP status, response body
and command completion.

```bash
(
  set -euo pipefail

  : "${TEST_NS:?Missing test namespace}"

  nodes=(
    p16v-vm
    p16v-wsl
    t480s-wsl
    macbook-lima
    asus-wsl
    rpi5
  )

  declare -A ips

  pass=0
  fail=0

  k() {
      K3S_CONFIG_FILE=/dev/null \
        kubectl -n "$TEST_NS" "$@"
  }

  for node in "${nodes[@]}"; do

      ips[$node]=$(k get pod "net-test-$node" \
        -o jsonpath='{.status.podIP}')

      test -n "${ips[$node]}"

      echo "$node ${ips[$node]}"

  done

  for round in 1 2 3 4 5; do

      echo "========== ROUND $round =========="

      for src in "${nodes[@]}"; do

          for dst in "${nodes[@]}"; do

              [ "$src" != "$dst" ] || continue

              printf '%-14s -> %-14s : ' "$src" "$dst"

              url="http://${ips[$dst]}:8080/"

              rc=0

              result=$(K3S_CONFIG_FILE=/dev/null \
                timeout 25s /usr/local/bin/kubectl \
                -n "$TEST_NS" \
                exec "net-test-$src" -- \
                wget -S -O - -T 8 "$url" 2>&1) || rc=$?

              if [ "$rc" -eq 0 ] &&
                 grep -Eq 'HTTP/[0-9.]+ 200' <<< "$result" &&
                 grep -Fq "${dst}-http-ok" <<< "$result"
              then
                  echo PASS
                  pass=$((pass+1))
              else
                  echo FAIL
                  printf '%s\n' "$result"
                  fail=$((fail+1))
              fi

          done

      done

  done

  echo "HTTP PASS: $pass/150"
  echo "HTTP FAIL: $fail/150"

  test "$pass" -eq 150
)
```

The original experiment performed two separate
validation campaigns.

| Campaign | Directed Paths | Rounds | Successful Requests |
|---|---:|---:|---:|
| Five AMD64 nodes | 20 | 5 | 100/100 |
| Raspberry Pi and five AMD64 nodes | 10 | 5 | 50/50 |
| Combined recorded results | 30 | 5 | 150/150 |

The consolidated script above reproduces the combined
test coverage in a single run.

### 16.6 DNS Resolution Test

Verify internal Kubernetes DNS and external DNS
from every node.

```bash
(
  set -eu

  : "${TEST_NS:?Missing test namespace}"

  for node in p16v-vm p16v-wsl t480s-wsl macbook-lima asus-wsl rpi5; do

      echo "========== $node =========="

      pod="net-test-$node"

      kubectl -n "$TEST_NS" exec "$pod" -- \
        cat /etc/resolv.conf

      for domain in \
        kubernetes.default.svc.cluster.local \
        kube-dns.kube-system.svc.cluster.local \
        github.com \
        registry-1.docker.io
      do

          echo "=== $domain ==="

          kubectl -n "$TEST_NS" exec "$pod" -- \
            nslookup "$domain"

      done

  done
)
```

The validated Raspberry Pi Pod used the following
DNS configuration.

```text
search default.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.43.0.10
options ndots:5
```

Expected internal Kubernetes DNS records:

| DNS Name | Address |
|---|---|
| kubernetes.default.svc.cluster.local | 10.43.0.1 |
| kube-dns.kube-system.svc.cluster.local | 10.43.0.10 |

External DNS answers may change over time.

### 16.7 Cross-Node File Integrity Test

The following test generates a 5 MiB random file on
each node and verifies SHA256 checksums after HTTP
transfer to every other node.

The complete test contains 30 directed transfers.

```bash
(
  set -euo pipefail

  : "${TEST_NS:?Missing test namespace}"

  nodes=(
    p16v-vm
    p16v-wsl
    t480s-wsl
    macbook-lima
    asus-wsl
    rpi5
  )

  declare -A ips
  declare -A hashes

  pass=0
  fail=0

  k() {
      K3S_CONFIG_FILE=/dev/null \
        kubectl -n "$TEST_NS" "$@"
  }

  for node in "${nodes[@]}"; do

      pod="net-test-$node"

      ips[$node]=$(k get pod "$pod" \
        -o jsonpath='{.status.podIP}')

      test -n "${ips[$node]}"

      k exec "$pod" -- \
        dd if=/dev/urandom \
          of=/tmp/test.bin \
          bs=1048576 count=5

      hashes[$node]=$(k exec "$pod" -- \
        sha256sum /tmp/test.bin |
        awk '{print $1}')

      test "${#hashes[$node]}" -eq 64

      echo "$node ${ips[$node]} ${hashes[$node]}"

  done

  for src in "${nodes[@]}"; do

      for dst in "${nodes[@]}"; do

          [ "$src" != "$dst" ] || continue

          printf '%-14s -> %-14s : ' "$src" "$dst"

          start=$(date +%s%3N)

          rc=0

          result=$(K3S_CONFIG_FILE=/dev/null \
            timeout 60s /usr/local/bin/kubectl \
            -n "$TEST_NS" exec "net-test-$src" -- \
            sh -c '
              wget -q -T 30 -O /tmp/download.bin "$1" &&
              sha256sum /tmp/download.bin
            ' sh "http://${ips[$dst]}:8080/test.bin" \
            2>&1) || rc=$?

          end=$(date +%s%3N)

          elapsed=$((end-start))

          actual=$(printf '%s\n' "$result" |
            awk '/\/tmp\/download.bin$/ {print $1}')

          if [ "$rc" -eq 0 ] &&
             [ "$actual" = "${hashes[$dst]}" ]
          then
              echo "PASS ${elapsed} ms"
              pass=$((pass+1))
          else
              echo "FAIL rc=$rc"
              printf '%s\n' "$result"
              fail=$((fail+1))
          fi

      done

  done

  echo "Transfer PASS: $pass/30"
  echo "Transfer FAIL: $fail/30"

  test "$pass" -eq 30
)
```

Recorded file integrity results:

| Campaign | File Size | Successful Transfers |
|---|---:|---:|
| Five AMD64 nodes | 5 MiB | 20/20 |
| Raspberry Pi and AMD64 nodes | 5 MiB | 10/10 |
| Combined recorded results | 5 MiB | 30/30 |

Recorded cross-architecture transfer durations:

| Node | Download from Pi | Transfer to Pi |
|---|---:|---:|
| p16v-vm | 4619 ms | 2495 ms |
| p16v-wsl | 501 ms | 1316 ms |
| t480s-wsl | 1439 ms | 6101 ms |
| macbook-lima | 945 ms | 1960 ms |
| asus-wsl | 2133 ms | 1336 ms |

These durations include kubectl execution overhead,
HTTP transfer and checksum calculation.

The results demonstrate file integrity and connectivity.
Dedicated throughput and latency benchmarks are still
required for real-time RAN workloads.

### 16.8 Clean Up Network Test Resources

Review the temporary resources.

```bash
kubectl -n "$TEST_NS" get all
```

Delete the dedicated test namespace created in
Section 16.3.

```bash
(
  set -eu

  : "${TEST_NS:?Missing test namespace}"

  if [[ ! "$TEST_NS" =~ ^oai-net-test-[0-9]+$ ]]; then
      echo "Unexpected namespace."
      exit 1
  fi

  kubectl delete namespace "$TEST_NS" \
    --timeout=180s
)
```

Verify cluster status.

```bash
kubectl get nodes

kubectl -n kube-system get ds

kubectl top nodes
```

### 16.9 Consolidated Validation Results

| Validation Item | Result |
|---|---|
| Kubernetes nodes | 6/6 Ready |
| Kubernetes API endpoints | 3/3 Healthy |
| Embedded etcd members | 3/3 Healthy |
| Cilium agents | 6/6 Ready |
| AMD64 Envoy | 5/5 Ready |
| ARM64 Envoy | 1/1 Ready |
| NVIDIA Device Plugin | 1/1 Ready |
| AMD64 HTTP connectivity | 100/100 PASS |
| ARM64 cross-node HTTP | 50/50 PASS |
| AMD64 file integrity | 20/20 PASS |
| ARM64 cross-node file integrity | 10/10 PASS |
| Internal DNS | PASS |
| External DNS | PASS |
| GPU scheduling | PASS |
| ARM64 scheduling | PASS |
| CUDA VectorAdd | PASS |

The table combines observations from separate
validation sessions conducted on December 12 and 13,
2026.

---

## 17. Cluster Monitoring and Maintenance

### 17.1 Continuous Cluster Monitoring

Run the following command on the Raspberry Pi.

```bash
K3S_CONFIG_FILE=/dev/null \
KUBECONFIG="$HOME/.kube/config" \
watch -n 30 '
  echo "========== OAI-Pi K3s Cluster =========="

  date

  echo
  echo "=== Cluster Nodes ==="

  kubectl get nodes \
    -L kubernetes.io/arch,GPU-Node,ARM-Node

  echo
  echo "=== Node Resources ==="

  kubectl top nodes

  echo
  echo "=== Cilium DaemonSets ==="

  kubectl -n kube-system get ds |
    grep -E "NAME|cilium"

  echo
  echo "=== NVIDIA Device Plugin ==="

  kubectl -n nvidia-device-plugin get pods -o wide

  echo
  echo "=== Non-running Pods ==="

  kubectl get pods -A \
    --field-selector=status.phase!=Running,status.phase!=Succeeded

  echo
  echo "=== Raspberry Pi Agent ==="

  systemctl show k3s-agent \
    -p ActiveState \
    -p MainPID \
    -p NRestarts
'
```

Press Ctrl+C to stop monitoring.

The non-running Pod filter does not detect every
container readiness or restart issue. Inspect container
status and events when investigating failures.

### 17.2 Monitor Kubernetes Nodes

```bash
kubectl get nodes -o wide -w
```

### 17.3 Monitor Cilium

```bash
kubectl -n kube-system get pods -o wide |
  grep cilium

kubectl -n kube-system get ds |
  grep cilium
```

### 17.4 Monitor GPU Resources

```bash
kubectl -n nvidia-device-plugin get pods -o wide

kubectl describe node p16v-wsl |
  grep -A 15 'Allocated resources:'
```

For continuous GPU utilization monitoring:

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3 \
  'watch -n 2 /usr/lib/wsl/lib/nvidia-smi'
```

### 17.5 Verify Service Autostart

On the Raspberry Pi:

```bash
for service in docker wg-quick@wg-oai k3s-agent; do

    echo "========== $service =========="

    systemctl is-enabled "$service"

    systemctl is-active "$service"

done
```

On a control-plane node:

```bash
systemctl is-enabled wg-quick@wg-oai

systemctl is-enabled k3s

systemctl is-active k3s
```

On a dedicated worker:

```bash
systemctl is-enabled wg-quick@wg-oai

systemctl is-enabled k3s-agent

systemctl is-active k3s-agent
```

### 17.6 Inspect Service Restart History

Control-plane node:

```bash
systemctl show k3s \
  -p ActiveState \
  -p ActiveEnterTimestamp \
  -p MainPID \
  -p NRestarts

sudo journalctl -u k3s \
  --since "1 hour ago" \
  --no-pager
```

Worker node:

```bash
systemctl show k3s-agent \
  -p ActiveState \
  -p ActiveEnterTimestamp \
  -p MainPID \
  -p NRestarts

sudo journalctl -u k3s-agent \
  --since "1 hour ago" \
  --no-pager
```

### 17.7 Manual etcd Backup

Run on a healthy K3s server.

```bash
snapshot="oai-pi-backup-$(date +%Y%m%d-%H%M%S)"

sudo k3s etcd-snapshot save \
  --name "$snapshot"

sudo k3s etcd-snapshot ls |
  grep -F "$snapshot"
```

Maintain protected off-node copies of:

- etcd snapshots.
- The matching K3s server token.
- WireGuard configuration and private keys.
- K3s configuration files.
- Custom Cilium deployment manifests.
- Raspberry Pi kernel-specific BTF artifacts.
- Application-specific persistent data.

An etcd snapshot does not contain application
persistent volume contents.

### 17.8 Verify Raspberry Pi Kernel Compatibility

After a Raspberry Pi kernel upgrade:

```bash
uname -r

getconf PAGESIZE

grep -E '^CONFIG_ARM64_VA_BITS=' \
  "/boot/config-$(uname -r)"

ls -lh /sys/kernel/btf/vmlinux 2>/dev/null || true

btf="/lib/modules/$(uname -r)/vmlinux-$(uname -r)"

if [ -r "$btf" ]; then
    pahole -F btf -C sk_buff "$btf" >/dev/null &&
      echo "External BTF parsing: PASS"
else
    echo "Matching external BTF file unavailable."
fi
```

Repeat Cilium agent, Envoy and cross-node network
validation after any kernel change.

---

## 18. Known Limitations and Engineering Considerations

### 18.1 WireGuard Hub Availability

The Raspberry Pi currently serves as the central
WireGuard hub.

A Raspberry Pi outage can interrupt communication
between the other Kubernetes nodes, including
the embedded etcd members.

Future improvements may include:

- Redundant VPN gateways.
- Direct peer-to-peer WireGuard connectivity.
- Independent management networking.
- Automated connectivity failover.

### 18.2 Kubernetes API Availability

Three Kubernetes API servers are operational.

The management kubeconfig and current Cilium deployment
use the initial server address as an explicit endpoint.

Future work should evaluate a redundant registration
and management endpoint.

### 18.3 WSL2 and Lima Lifecycle

Linux services are configured through systemd.

Their availability also depends on the lifecycle
of the Windows and macOS virtualization environments.

The current project does not automate Windows startup
of WSL distributions.

### 18.4 Raspberry Pi Kernel Compatibility

The external BTF artifact is kernel-specific.

Kernel upgrades may require rebuilding matching
debug metadata or selecting a kernel with native
BTF support.

The Raspberry Pi kernel configuration must also
remain compatible with the selected Envoy allocator.

### 18.5 Cilium Upgrade Management

The custom ARM64 Envoy DaemonSet is maintained
separately from the original Helm release.

Future Cilium upgrades must preserve architecture
selection, review upstream template changes and
validate the third-party ARM64 image.

The current AMD64 Envoy update strategy is OnDelete.

Plan controlled Pod replacement when upgrading the
official Envoy image or changing its configuration.

### 18.6 GPU Resource Constraints

The current GPU worker provides one NVIDIA GPU
with 8 GB of device memory.

The default configuration supports exclusive
GPU allocation.

Future AI-RAN experiments may require:

- GPU memory profiling.
- Concurrent inference scheduling.
- GPU time slicing.
- Model quantization.
- CPU and GPU workload coordination.
- Distributed inference experimentation.

### 18.7 Network Performance

The current validation establishes functional
connectivity and file integrity.

The traffic path includes virtualization, WireGuard
and Cilium VXLAN encapsulation.

Further testing is required for:

- End-to-end latency.
- Jitter.
- Packet loss.
- Sustained throughput.
- MTU and fragmentation.
- SCTP communication.
- GTP-U communication.
- ZeroMQ transport.
- Real-time RAN scheduling.
- Distributed radio simulation timing.

### 18.8 Persistent Storage

The current validation does not establish a distributed
persistent storage platform for 5G applications.

Future deployment work must define persistent volume
requirements, backup procedures and failure recovery
for stateful services.

### 18.9 Control-Plane Resource Contention

Control-plane nodes currently accept application
workloads.

Resource requests, limits and scheduling policies
should protect etcd and Kubernetes control-plane
processes during CPU-intensive experiments.

---

## 19. OAI-OCUDU and AI-RAN Roadmap

### 19.1 Target Architecture

The following diagram presents the proposed application
architecture for the next development phase.

Application placement and communication interfaces
remain subject to experimental validation.

```mermaid
flowchart TD
    subgraph Core["5G Core Network"]
        AMF["Open5GS AMF"]
        SMF["Open5GS SMF"]
        UPF["Open5GS UPF"]
        DB["Subscriber Database"]
    end

    subgraph RAN["Radio Access Network"]
        UE["OAI NR UE"]
        GNB["OCUDU gNB"]
        CU["CU Components"]
        DU["DU Components"]
    end

    subgraph RIC["RAN Intelligent Controller"]
        FLEX["FlexRIC"]
        KPM["KPM Monitoring xApp"]
        CTRL["Control xApp"]
    end

    subgraph AI["AI-RAN Computing"]
        DATA["Telemetry and Dataset"]
        TRAIN["GPU Model Training"]
        INFER["AI Inference"]
    end

    subgraph Infra["Heterogeneous K3s"]
        CPU["AMD64 Computing"]
        ARM["ARM64 Edge Computing"]
        GPU["NVIDIA GPU Worker"]
    end

    UE <-->|ZeroMQ| GNB

    GNB --- CU
    GNB --- DU

    GNB <-->|N2 SCTP| AMF
    GNB <-->|N3 GTP-U| UPF

    AMF --- SMF
    SMF --- UPF
    AMF -.->|Subscriber services| DB

    CU <-->|E2| FLEX
    DU <-->|E2| FLEX

    FLEX --> KPM
    KPM --> DATA
    DATA --> TRAIN
    TRAIN --> INFER
    INFER --> CTRL
    CTRL --> FLEX

    CPU -.-> Core
    ARM -.-> RAN
    GPU -.-> AI

    style GPU fill:#76b900,color:#000
    style TRAIN fill:#d5f5e3,color:#000
    style INFER fill:#d5f5e3,color:#000
    style ARM fill:#f5b7b1,color:#000
```

The diagram is a conceptual research architecture.

The gNB, CU and DU boxes represent logical RAN functions.
The implementation may initially use an integrated gNB
before introducing separate CU and DU workloads.

Additional 5G Core network functions are omitted from
the diagram for clarity.

### 19.2 Phase 1: Kubernetes Infrastructure

Status: Completed for the current laboratory baseline.

- Deploy the heterogeneous K3s cluster.
- Establish WireGuard connectivity.
- Configure embedded etcd high availability.
- Deploy Cilium networking.
- Integrate the Raspberry Pi ARM64 worker.
- Enable NVIDIA GPU scheduling.
- Validate cross-architecture communication.

### 19.3 Phase 2: Open5GS Deployment

Status: Planned.

- Define Kubernetes namespaces.
- Prepare container image inventory.
- Define ConfigMaps and Secrets.
- Deploy subscriber data storage.
- Deploy 5G Core network functions.
- Validate service discovery.
- Validate SBI communication.
- Validate N2 and N3 connectivity.
- Establish subscriber provisioning procedures.

### 19.4 Phase 3: OAI and OCUDU Integration

Status: Planned.

- Review existing Docker-based deployment artifacts.
- Identify image architecture compatibility.
- Prepare Kubernetes workload manifests.
- Deploy an integrated OCUDU gNB.
- Deploy OAI NR UE.
- Establish ZeroMQ transport.
- Validate UE registration.
- Validate PDU session establishment.
- Validate user-plane connectivity.
- Compare with the existing Docker baseline.

### 19.5 Phase 4: FlexRIC and E2 Integration

Status: Planned.

- Deploy FlexRIC.
- Establish E2 connectivity.
- Validate E2 node identities.
- Deploy KPM monitoring xApps.
- Validate application subscriptions.
- Collect radio performance measurements.
- Compare KPM measurements with traffic statistics.
- Validate subscription cleanup and recovery.

### 19.6 Phase 5: AI-RAN Research

Status: Planned.

- Establish a telemetry collection pipeline.
- Prepare reproducible training datasets.
- Deploy GPU-accelerated training workloads.
- Develop AI inference services.
- Integrate inference with RAN monitoring.
- Evaluate closed-loop resource management.
- Compare CPU, GPU and ARM execution.
- Measure end-to-end decision latency.
- Evaluate resource efficiency and scalability.

### 19.7 Experimental Reproducibility

Each future deployment should include:

- Versioned Kubernetes manifests.
- Container image references.
- Configuration templates.
- Installation scripts.
- Automated validation scripts.
- Cleanup procedures.
- Recorded test results.
- Known limitations.
- Reproduction instructions.

The existing Docker-based OAI-Pi and OCUDU deployment
remains the reference baseline for Kubernetes migration.

---

## 20. References

### Kubernetes and K3s

- [Kubernetes Documentation](https://kubernetes.io/docs/)
- [K3s Documentation](https://docs.k3s.io/)
- [K3s Installation](https://docs.k3s.io/installation)
- [K3s Configuration](https://docs.k3s.io/installation/configuration)
- [K3s Embedded etcd HA](https://docs.k3s.io/datastore/ha-embedded)
- [K3s Backup and Restore](https://docs.k3s.io/datastore/backup-restore)
- [K3s Helm Integration](https://docs.k3s.io/helm)
- [K3s Advanced Options](https://docs.k3s.io/advanced)

### Networking

- [WireGuard](https://www.wireguard.com/)
- [WireGuard Quick Start](https://www.wireguard.com/quickstart/)
- [Cilium Documentation](https://docs.cilium.io/)
- [Cilium on K3s](https://docs.cilium.io/en/stable/installation/k3s/)
- [Cilium Source Code](https://github.com/cilium/cilium)
- [Cilium Proxy](https://github.com/cilium/proxy)

### Linux and Raspberry Pi

- [Raspberry Pi Documentation](https://www.raspberrypi.com/documentation/)
- [Raspberry Pi Linux Kernel](https://github.com/raspberrypi/linux)
- [Raspberry Pi Package Archive](https://archive.raspberrypi.com/debian/)
- [Linux Kernel BTF Documentation](https://docs.kernel.org/bpf/btf.html)
- [Linux Kernel BPF Documentation](https://docs.kernel.org/bpf/)

### NVIDIA GPU

- [NVIDIA Kubernetes Device Plugin](https://github.com/NVIDIA/k8s-device-plugin)
- [NVIDIA Container Toolkit](https://github.com/NVIDIA/nvidia-container-toolkit)
- [NVIDIA CUDA on WSL](https://docs.nvidia.com/cuda/wsl-user-guide/)
- [Kubernetes GPU Scheduling](https://kubernetes.io/docs/tasks/manage-gpus/scheduling-gpus/)
- [OAI-Pi NVIDIA GPU Deployment Guide](infrastructure/nvidia/README.md)

### 5G and Open RAN

- [OpenAirInterface](https://openairinterface.org/)
- [Open5GS](https://open5gs.org/)
- [OCUDU](https://ocudu.org/)
- [FlexRIC](https://gitlab.eurecom.fr/mosaic5g/flexric)
- [O-RAN Alliance](https://www.o-ran.org/)

### Third-Party ARM64 Compatibility Image

- [Raspberry Pi Cilium Envoy Image](https://hub.docker.com/r/apetutschnig/rpi-cilium-envoy)

The third-party image reference is included for
reproducibility of the recorded laboratory experiment.

Review its provenance and compatibility before reuse.

---

<!-- OAI-K3S-README-PART-3B-END -->

---

### Documentation Address Sanitization

Personal infrastructure addresses in the historical examples
have been replaced with documentation-only IPv4 addresses.

- `192.0.2.0/24` represents an example private overlay network.
- `198.51.100.0/24` represents an example local network.
- `developer` represents a generic local user account.
- `example.com` represents a documentation-only email domain.

These example addresses must not be used as actual deployment
parameters. Substitute the appropriate locally managed addresses
when reproducing the documented procedures.

Kubernetes Pod CIDRs, Service CIDRs, cluster DNS references
and functional deployment settings are preserved.

<!-- MINIMIND-K3S-BASELINE-20261224 -->

## MiniMind AI-RAN Application Deployment

The MiniMind application baseline was validated on
December 24, 2026.

The deployment includes model initialization, GPU vLLM
inference, a CPU tool-calling agent and Operator V3.

- [AI-RAN research and training](ai-ran/README.md)
- [MiniMind deployment and acceptance](ai-ran/deployment/minimind/README.md)

Continual learning and AI-RAN-specific tools remain
future research objectives.
