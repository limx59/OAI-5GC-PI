# NVIDIA GPU Support for K3s

> **Username convention:** `develop` is an example Linux and SSH username used throughout this document. Replace it with your actual username before executing the commands. Adjust the IP addresses and network interfaces to match your deployment environment.

This directory provides NVIDIA GPU deployment manifests,
installation scripts and automated validation tools for the
OAI-Pi heterogeneous Kubernetes infrastructure.

The deployment enables GPU-accelerated workloads for future
AI-RAN, machine learning, intelligent RAN control and
CUDA-based experiments.

## Table of Contents

- [1. Architecture](#1-architecture)
- [2. Validated Environment](#2-validated-environment)
- [3. Directory Structure](#3-directory-structure)
- [4. Prerequisites](#4-prerequisites)
- [5. NVIDIA Container Toolkit Installation](#5-nvidia-container-toolkit-installation)
- [6. K3s Runtime Configuration](#6-k3s-runtime-configuration)
- [7. GPU Node Labeling](#7-gpu-node-labeling)
- [8. NVIDIA Device Plugin Deployment](#8-nvidia-device-plugin-deployment)
- [9. GPU Resource Verification](#9-gpu-resource-verification)
- [10. CUDA Computation Test](#10-cuda-computation-test)
- [11. GPU Workload Scheduling](#11-gpu-workload-scheduling)
- [12. Validation Results](#12-validation-results)
- [13. Restart and Recovery](#13-restart-and-recovery)
- [14. Troubleshooting](#14-troubleshooting)
- [15. References](#15-references)

## 1. Architecture

### 1.1 Heterogeneous K3s Cluster

The OAI-Pi cluster combines AMD64 and ARM64 computing
resources across physical machines, virtual machines,
WSL2 environments and Raspberry Pi.

All Kubernetes nodes communicate through WireGuard.
Cilium provides Pod networking using VXLAN.

```mermaid
flowchart TD
    subgraph Management["Cluster Management"]
        CLI["Raspberry Pi 5<br/>kubectl / Git / Scripts"]
    end

    subgraph Control["K3s Control Plane"]
        VM["P16v VMware<br/>192.0.2.5"]
        T480["T480s WSL2<br/>192.0.2.6"]
        MAC["MacBook Lima<br/>192.0.2.7"]
    end

    subgraph Network["Cluster Networking"]
        WG["WireGuard VPN<br/>192.0.2.0/24"]
        CNI["Cilium VXLAN<br/>Pod Network 10.42.0.0/16"]
    end

    subgraph Workers["Worker Nodes"]
        P16["P16v WSL2<br/>GPU Worker<br/>192.0.2.3"]
        ASUS["ASUS WSL2<br/>CPU Worker<br/>192.0.2.2"]
        RPI["Raspberry Pi 5<br/>ARM64 Worker<br/>192.0.2.1"]
    end

    CLI -->|Kubernetes API| VM

    VM <-->|etcd| T480
    T480 <-->|etcd| MAC
    MAC <-->|etcd| VM

    VM --- WG
    T480 --- WG
    MAC --- WG

    WG --- CNI

    CNI --- P16
    CNI --- ASUS
    CNI --- RPI

    P16 --> GPU["NVIDIA RTX 2000 Ada<br/>8 GB GPU"]

    style GPU fill:#76b900,color:#000
    style P16 fill:#d5f5e3,color:#000
    style RPI fill:#fadbd8,color:#000
```

The Raspberry Pi serves as both the management machine
and an ARM64 worker.

The three control-plane nodes are also available for
regular workload scheduling.

### 1.2 NVIDIA GPU Software Architecture

```mermaid
flowchart TD
    User["kubectl / Deployment Scripts"]

    subgraph Kubernetes["K3s Control Plane"]
        API["Kubernetes API Server"]
        Helm["K3s Helm Controller"]
        Scheduler["Kubernetes Scheduler"]
    end

    subgraph WSL["P16v WSL2 GPU Worker"]
        Plugin["NVIDIA Device Plugin"]
        Kubelet["Kubelet"]
        Runtime["K3s containerd"]
        Toolkit["NVIDIA Container Toolkit"]
        CUDA["CUDA Application Container"]
        DXG["WSL2 GPU Interface<br/>/dev/dxg"]
    end

    subgraph Windows["Windows Host"]
        Driver["NVIDIA Windows Driver"]
        GPU["NVIDIA RTX 2000 Ada Laptop GPU"]
    end

    User --> API
    API --> Helm
    Helm -->|Deploy| Plugin
    Plugin -->|Register GPU| Kubelet
    Kubelet -->|Report GPU resources| API
    API --> Scheduler
    Scheduler -->|Schedule GPU Pod| Kubelet
    Kubelet --> Runtime
    Runtime --> Toolkit
    Toolkit -->|Configure GPU access| CUDA
    CUDA --> DXG
    DXG --> Driver
    Driver --> GPU

    style GPU fill:#76b900,color:#000
    style CUDA fill:#d5f5e3,color:#000
    style Plugin fill:#d6eaf8,color:#000
```

The NVIDIA Device Plugin registers GPU resources with
the kubelet.

Kubernetes exposes the GPU through the extended resource
`nvidia.com/gpu`.

The NVIDIA runtime provides GPU access to containers
scheduled on the GPU worker.

## 2. Validated Environment

### 2.1 Software and Hardware

| Component | Version or Configuration |
|---|---|
| Kubernetes | K3s v1.36.7+k3s1 |
| Container runtime | containerd 2.3.7-k3s1.36 |
| Network plugin | Cilium v1.20.5 |
| Overlay network | VXLAN |
| VPN | WireGuard |
| GPU worker | p16v-wsl |
| Operating system | Ubuntu 26.04.1 LTS |
| Virtualization | WSL2 |
| CPU architecture | amd64 |
| GPU | NVIDIA RTX 2000 Ada Laptop GPU |
| GPU memory | 8 GB |
| NVIDIA Container Toolkit | 1.20.2-1 |
| NVIDIA Device Plugin | v0.20.2 |
| CUDA validation image | CUDA 12.5.0 |
| RuntimeClass | nvidia |
| Deployment method | K3s Helm Controller |

### 2.2 Cluster Nodes

| Node | IP Address | Architecture | Role |
|---|---|---|---|
| p16v-vm | 192.0.2.5 | amd64 | Control Plane / etcd / Worker |
| t480s-wsl | 192.0.2.6 | amd64 | Control Plane / etcd / Worker |
| macbook-lima | 192.0.2.7 | amd64 | Control Plane / etcd / Worker |
| p16v-wsl | 192.0.2.3 | amd64 | GPU Worker |
| asus-wsl | 192.0.2.2 | amd64 | CPU Worker |
| rpi5 | 192.0.2.1 | arm64 | ARM Worker / Management |

### 2.3 Kubernetes Network

| Network | CIDR |
|---|---|
| WireGuard | 192.0.2.0/24 |
| Pod Network | 10.42.0.0/16 |
| Service Network | 10.43.0.0/16 |
| CoreDNS | 10.43.0.10 |

## 3. Directory Structure

| File | Description |
|---|---|
| README.md | Deployment and operation guide |
| install.sh | Automated installation and dry run |
| verify.sh | GPU resource verification |
| test-cuda.sh | Automated CUDA computation test |
| nvidia-device-plugin.yaml | K3s HelmChart manifest |
| cuda-vectoradd-test.yaml | CUDA VectorAdd test Pod |

Enter the NVIDIA deployment directory from the repository root.

```bash
cd k3s/infrastructure/nvidia
```

For the validated Raspberry Pi development environment, use:

```bash
cd "$HOME/Work/oai-5gc-pi-review/k3s/infrastructure/nvidia"
```

Verify the deployment files.

```bash
ls -lh

bash -n install.sh
bash -n verify.sh
bash -n test-cuda.sh
```

## 4. Prerequisites

### 4.1 GPU Worker Requirements

- NVIDIA GPU with a compatible Windows driver.
- WSL2 with GPU acceleration enabled.
- Ubuntu Linux with systemd enabled.
- A running K3s agent.
- Connectivity to the Kubernetes control plane.
- Access to NVIDIA container registries.

For WSL2, the Windows host provides the GPU driver.
Do not install a separate Linux NVIDIA display driver
inside the WSL2 environment.

### 4.2 Management Environment

Run the following commands on the Raspberry Pi.

```bash
export KUBECONFIG="$HOME/.kube/config"

kubectl() {
    K3S_CONFIG_FILE=/dev/null /usr/local/bin/kubectl "$@"
}

kubectl version --client

kubectl config current-context

kubectl cluster-info

kubectl get nodes -o wide
```

Verify the HelmChart CRD.

```bash
kubectl get crd helmcharts.helm.cattle.io
```

Verify the NVIDIA RuntimeClass.

```bash
kubectl get runtimeclass nvidia
```

The kubeconfig must have sufficient permissions to manage
HelmChart resources and test Pods.

Never commit kubeconfig files, authentication tokens or
private keys to the Git repository.

### 4.3 Verify WSL2 GPU Access

Connect to the GPU worker from the Raspberry Pi.

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3
```

Run the following commands inside the GPU worker.

```bash
hostname

uname -a

cat /etc/os-release

cat /etc/wsl.conf

systemctl is-active k3s-agent

ls -lh /dev/dxg

ls -lh /usr/lib/wsl/lib/libcuda.so.1
```

Verify NVIDIA GPU visibility.

```bash
/usr/lib/wsl/lib/nvidia-smi
```

Display GPU information.

```bash
/usr/lib/wsl/lib/nvidia-smi \
  --query-gpu=name,driver_version,memory.total \
  --format=csv
```

Continue only after the GPU is visible inside WSL2.

## 5. NVIDIA Container Toolkit Installation

Execute this section on the P16v WSL2 GPU worker.

Skip installation when the required toolkit is already
installed and working.

### 5.1 Install System Dependencies

```bash
sudo apt-get update

sudo apt-get install -y \
  curl \
  gnupg \
  ca-certificates
```

### 5.2 Configure the NVIDIA Repository

The following script prevents overwriting existing
repository configuration files.

```bash
(
  set -euo pipefail

  key=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
  list=/etc/apt/sources.list.d/nvidia-container-toolkit.list

  for file in "$key" "$list"; do
    if [ -e "$file" ] || [ -L "$file" ]; then
      echo "Configuration already exists: $file"
      exit 1
    fi
  done

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  url=https://nvidia.github.io/libnvidia-container

  curl -fsSL "$url/gpgkey" |
    gpg --dearmor -o "$tmp/nvidia.gpg"

  curl -fsSL \
    "$url/stable/deb/nvidia-container-toolkit.list" |
    sed "s#^deb https://#deb [signed-by=$key] https://#g" \
    > "$tmp/nvidia.list"

  grep -F "deb [signed-by=$key]" "$tmp/nvidia.list"

  sudo install -m 0644 "$tmp/nvidia.gpg" "$key"
  sudo install -m 0644 "$tmp/nvidia.list" "$list"

  sudo apt-get update

  apt-cache policy nvidia-container-toolkit
)
```

### 5.3 Check Available Package Versions

```bash
apt-cache policy \
  nvidia-container-toolkit \
  nvidia-container-toolkit-base \
  libnvidia-container-tools \
  libnvidia-container1
```

### 5.4 Simulate Installation

The validated deployment uses version 1.20.2-1.

```bash
sudo apt-get -s install --no-install-recommends \
  nvidia-container-toolkit=1.20.2-1 \
  nvidia-container-toolkit-base=1.20.2-1 \
  libnvidia-container-tools=1.20.2-1 \
  libnvidia-container1=1.20.2-1
```

Review the proposed package changes before proceeding.

### 5.5 Install NVIDIA Container Toolkit

```bash
sudo apt-get install -y --no-install-recommends \
  nvidia-container-toolkit=1.20.2-1 \
  nvidia-container-toolkit-base=1.20.2-1 \
  libnvidia-container-tools=1.20.2-1 \
  libnvidia-container1=1.20.2-1
```

### 5.6 Verify Installation

```bash
nvidia-ctk --version

sudo nvidia-container-cli info

sudo nvidia-ctk cdi list

sudo ls -lh /var/lib/rancher/k3s/data/current/bin/runc
```

Verify the NVIDIA runtime using the bundled K3s runc.

```bash
sudo env \
  PATH="/var/lib/rancher/k3s/data/current/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
  /usr/bin/nvidia-container-runtime --version
```

The temporary PATH setting allows the diagnostic command
to discover the K3s bundled runc executable.

Return to the Raspberry Pi management shell.

```bash
exit
```

## 6. K3s Runtime Configuration

### 6.1 Check Existing Workloads

Run on the Raspberry Pi.

```bash
kubectl get pods -A \
  --field-selector spec.nodeName=p16v-wsl \
  -o wide
```

Review active workloads before restarting the agent.

### 6.2 Restart the GPU Worker Agent

Perform this operation after the initial installation
of NVIDIA Container Toolkit.

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3 '
  set -eu

  sudo systemctl restart k3s-agent

  sudo systemctl is-active k3s-agent

  sudo grep -i -A 8 nvidia \
    /var/lib/rancher/k3s/agent/etc/containerd/config.toml
'
```

Verify that the generated containerd configuration includes
the NVIDIA runtime handler.

Expected runtime properties include:

```text
Runtime handler: nvidia
Runtime type: io.containerd.runc.v2
BinaryName: /usr/bin/nvidia-container-runtime
SystemdCgroup: true
```

K3s manages the generated containerd configuration.
Avoid manually editing the generated config.toml file.

### 6.3 Verify Worker Recovery

```bash
kubectl wait \
  --for=condition=Ready \
  node/p16v-wsl \
  --timeout=180s

kubectl get node p16v-wsl -o wide

kubectl get runtimeclass nvidia
```

## 7. GPU Node Labeling

Assign a GPU-specific scheduling label.

```bash
kubectl label node p16v-wsl GPU-Node=true
```

Verify the label.

```bash
kubectl get nodes \
  -L kubernetes.io/arch,GPU-Node,ARM-Node
```

List all GPU workers.

```bash
kubectl get nodes -l GPU-Node=true -o wide
```

The cluster uses the following custom labels.

| Label | Purpose |
|---|---|
| GPU-Node=true | NVIDIA GPU workloads |
| ARM-Node=true | ARM-based workloads |

The GPU label controls node selection.
Applications must request the nvidia.com/gpu resource
to allocate an actual GPU.

## 8. NVIDIA Device Plugin Deployment

### 8.1 Deployment Configuration

The deployment uses the built-in K3s Helm Controller.

| Parameter | Value |
|---|---|
| HelmChart namespace | kube-system |
| Target namespace | nvidia-device-plugin |
| Chart version | 0.20.2 |
| RuntimeClass | nvidia |
| Node selector | GPU-Node=true |
| MIG strategy | none |
| Device discovery | nvml |
| Device list strategy | envvar |
| Device ID strategy | uuid |
| GPU Feature Discovery | Disabled |
| Node Feature Discovery | Disabled |

### 8.2 HelmChart Manifest

Source file: [nvidia-device-plugin.yaml](nvidia-device-plugin.yaml)

```yaml
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata:
  name: nvidia-device-plugin
  namespace: kube-system
spec:
  repo: https://nvidia.github.io/k8s-device-plugin
  chart: nvidia-device-plugin
  version: "0.20.2"
  targetNamespace: nvidia-device-plugin
  createNamespace: true
  failurePolicy: abort
  valuesContent: |-
    runtimeClassName: nvidia

    nodeSelector:
      GPU-Node: "true"

    affinity:
      nodeAffinity:
        requiredDuringSchedulingIgnoredDuringExecution:
          nodeSelectorTerms:
            - matchExpressions:
                - key: GPU-Node
                  operator: In
                  values:
                    - "true"

    devicePlugin:
      enabled: true

    migStrategy: none
    failOnInitError: true
    deviceDiscoveryStrategy: nvml
    deviceListStrategy: envvar
    deviceIDStrategy: uuid

    gfd:
      enabled: false

    nfd:
      enabled: false
```

### 8.3 Automated Installation

Enter the deployment directory on the Raspberry Pi.

```bash
cd "$HOME/Work/oai-5gc-pi-review/k3s/infrastructure/nvidia"
```

Ensure the scripts are executable.

```bash
chmod +x install.sh verify.sh test-cuda.sh
```

Perform server-side validation.

```bash
./install.sh --dry-run
```

Expected output for an existing matching installation:

```text
helmchart.helm.cattle.io/nvidia-device-plugin unchanged (server dry run)
=== Dry Run Passed ===
No cluster resources were modified.
```

Install or update the NVIDIA Device Plugin when required.

```bash
./install.sh --apply
```

### 8.4 Manual Installation

Alternatively, apply the HelmChart manifest directly.

```bash
kubectl apply --dry-run=server \
  -f nvidia-device-plugin.yaml
```

```bash
kubectl apply -f nvidia-device-plugin.yaml
```

Choose either automated or manual installation.

### 8.5 Monitor Deployment

```bash
kubectl -n kube-system get helmchart \
  nvidia-device-plugin

kubectl -n kube-system get jobs |
  grep nvidia

kubectl -n nvidia-device-plugin get ds,pods -o wide
```

Wait for the DaemonSet.

```bash
kubectl -n nvidia-device-plugin wait \
  --for=create \
  daemonset/nvidia-device-plugin \
  --timeout=180s

kubectl -n nvidia-device-plugin rollout status \
  daemonset/nvidia-device-plugin \
  --timeout=180s
```

## 9. GPU Resource Verification

### 9.1 Automated Verification

```bash
./verify.sh
```

Expected result:

```text
========== SUMMARY ==========
Device Plugin Ready: 1/1
Total Allocatable GPUs: 1
NVIDIA Device Plugin Verification: PASS
```

### 9.2 Check GPU Capacity

```bash
kubectl get nodes \
  -o custom-columns='NAME:.metadata.name,ARCH:.status.nodeInfo.architecture,GPU-CAPACITY:.status.capacity.nvidia\.com/gpu,GPU-ALLOCATABLE:.status.allocatable.nvidia\.com/gpu'
```

Validated resource registration:

```text
NAME           ARCH    GPU-CAPACITY   GPU-ALLOCATABLE
asus-wsl       amd64   <none>         <none>
macbook-lima   amd64   <none>         <none>
p16v-vm        amd64   <none>         <none>
p16v-wsl       amd64   1              1
rpi5           arm64   <none>         <none>
t480s-wsl      amd64   <none>         <none>
```

### 9.3 Check GPU Allocation

```bash
kubectl describe node p16v-wsl |
  grep -A 15 'Allocated resources:'
```

Allocatable represents the GPU capacity exposed to
the Kubernetes scheduler. Existing GPU requests must
also be considered when determining available capacity.

### 9.4 Monitor GPU Utilization

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3 \
  '/usr/lib/wsl/lib/nvidia-smi'
```

Continuous monitoring:

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3 \
  'watch -n 2 /usr/lib/wsl/lib/nvidia-smi'
```

## 10. CUDA Computation Test

### 10.1 CUDA Test Manifest

Source file: [cuda-vectoradd-test.yaml](cuda-vectoradd-test.yaml)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: cuda-vectoradd-test
  namespace: nvidia-device-plugin
spec:
  restartPolicy: Never
  runtimeClassName: nvidia
  nodeSelector:
    GPU-Node: "true"
  containers:
    - name: cuda-vectoradd
      image: nvcr.io/nvidia/k8s/cuda-sample:vectoradd-cuda12.5.0-ubuntu22.04
      imagePullPolicy: IfNotPresent
      resources:
        limits:
          nvidia.com/gpu: 1
```

### 10.2 Automated CUDA Test

Run the following command when one GPU is available.

```bash
./test-cuda.sh
```

The script performs the following operations:

1. Checks for an existing test Pod.
2. Validates the Kubernetes manifest.
3. Creates a Pod requesting one NVIDIA GPU.
4. Waits for CUDA execution to complete.
5. Verifies the application output.
6. Attempts to remove the test Pod on exit.

The default timeout is 180 seconds.

### 10.3 Manual CUDA Test

The following commands provide an alternative manual
validation workflow.

Validate the manifest.

```bash
kubectl create --dry-run=server \
  -f cuda-vectoradd-test.yaml
```

Create a fresh Pod.

```bash
kubectl create -f cuda-vectoradd-test.yaml
```

Wait for successful completion.

```bash
kubectl -n nvidia-device-plugin wait \
  --for=jsonpath='{.status.phase}'=Succeeded \
  pod/cuda-vectoradd-test \
  --timeout=180s
```

Inspect scheduling information.

```bash
kubectl -n nvidia-device-plugin get pod \
  cuda-vectoradd-test -o wide
```

Read CUDA application logs.

```bash
kubectl -n nvidia-device-plugin logs \
  cuda-vectoradd-test
```

Verify the computation result.

```bash
kubectl -n nvidia-device-plugin logs \
  cuda-vectoradd-test |
  grep -F 'Test PASSED'
```

Remove the manually created test Pod after collecting
the results.

```bash
kubectl -n nvidia-device-plugin delete pod \
  cuda-vectoradd-test
```

## 11. GPU Workload Scheduling

GPU workloads use three Kubernetes configuration fields.

| Configuration | Purpose |
|---|---|
| runtimeClassName | Select NVIDIA runtime |
| nodeSelector | Select GPU-enabled workers |
| resources.limits | Allocate GPU devices |

The following example creates an independent GPU test Job.

```bash
kubectl create -f - <<'YAML'
apiVersion: batch/v1
kind: Job
metadata:
  name: oai-pi-gpu-example
  namespace: default
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 300
  ttlSecondsAfterFinished: 600
  template:
    spec:
      restartPolicy: Never
      runtimeClassName: nvidia
      nodeSelector:
        GPU-Node: "true"
      containers:
        - name: cuda-vectoradd
          image: nvcr.io/nvidia/k8s/cuda-sample:vectoradd-cuda12.5.0-ubuntu22.04
          imagePullPolicy: IfNotPresent
          resources:
            limits:
              nvidia.com/gpu: 1
YAML
```

Verify execution.

```bash
kubectl -n default wait \
  --for=condition=complete \
  job/oai-pi-gpu-example \
  --timeout=300s

kubectl -n default get pods \
  -l job-name=oai-pi-gpu-example -o wide

kubectl -n default logs job/oai-pi-gpu-example
```

Clean up the example Job.

```bash
kubectl -n default delete job \
  oai-pi-gpu-example --ignore-not-found
```

This Job is an additional scheduling example.
The recorded validation results below were obtained
using the CUDA test Pod.

GPU sharing, time slicing, MPS and MIG are outside
the current deployment scope.

## 12. Validation Results

Validation date: December 13, 2026.

### 12.1 Infrastructure Validation

| Test | Result |
|---|---|
| Kubernetes API health | PASS |
| HelmChart validation | PASS |
| NVIDIA RuntimeClass | PASS |
| Device Plugin readiness | PASS |
| GPU worker readiness | PASS |
| GPU registration | PASS |
| GPU scheduling | PASS |
| CUDA computation | PASS |
| Test Pod cleanup | PASS |

### 12.2 CUDA Execution Results

```text
[Vector addition of 50000 elements]
Copy input data from the host memory to the CUDA device
CUDA kernel launch with 196 blocks of 256 threads
Copy output data from the CUDA device to the host memory
Test PASSED
Done
```

### 12.3 Automated Test Summary

```text
========== SUMMARY ==========
GPU Node: p16v-wsl
Pod Phase: Succeeded
Elapsed Time: 12 seconds
CUDA VectorAdd Test: PASS
```

| Metric | Result |
|---|---|
| GPU worker | p16v-wsl |
| GPU allocation | 1 |
| Vector elements | 50,000 |
| CUDA blocks | 196 |
| Threads per block | 256 |
| Pod execution status | Succeeded |
| Total validation time | 12 seconds |
| Pod restart count | 0 |
| Automatic cleanup | Successful |

The measured duration includes Kubernetes scheduling,
container startup, status polling and application execution.

Dedicated benchmarking is required to measure GPU
computation performance and AI-RAN workload latency.

## 13. Restart and Recovery

### 13.1 Verify Worker Services

Run from the Raspberry Pi.

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3 '
  echo "=== WireGuard ==="
  systemctl is-enabled wg-quick@wg-oai
  systemctl is-active wg-quick@wg-oai

  echo "=== K3s Agent ==="
  systemctl is-enabled k3s-agent
  systemctl is-active k3s-agent

  echo "=== NVIDIA CDI ==="
  systemctl status nvidia-cdi-refresh.path --no-pager

  echo "=== GPU ==="
  /usr/lib/wsl/lib/nvidia-smi
'
```

### 13.2 Verify GPU Recovery

After starting the WSL2 distribution again, run:

```bash
cd "$HOME/Work/oai-5gc-pi-review/k3s/infrastructure/nvidia"

kubectl wait \
  --for=condition=Ready \
  node/p16v-wsl \
  --timeout=180s

./verify.sh
```

Repeat the CUDA computation test when the GPU is available.

```bash
./test-cuda.sh
```

Automatic Windows startup of the WSL2 distribution
is outside the current configuration scope.

## 14. Troubleshooting

### 14.1 NVIDIA GPU Is Not Visible

Run on the GPU worker.

```bash
ls -lh /dev/dxg

/usr/lib/wsl/lib/nvidia-smi

sudo nvidia-container-cli info
```

Verify the Windows NVIDIA driver and WSL2 GPU interface.

### 14.2 NVIDIA Runtime Cannot Find runc

Run on the GPU worker.

```bash
sudo ls -lh /var/lib/rancher/k3s/data/current/bin/runc

sudo env \
  PATH="/var/lib/rancher/k3s/data/current/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
  /usr/bin/nvidia-container-runtime --version
```

The K3s installation includes its own runc executable.

### 14.3 HelmChart Installation Failure

Run on the management machine.

```bash
kubectl -n kube-system describe helmchart \
  nvidia-device-plugin

kubectl -n kube-system get jobs |
  grep nvidia

kubectl -n kube-system get pods |
  grep nvidia
```

### 14.4 Device Plugin Is Not Running

```bash
kubectl -n nvidia-device-plugin get pods -o wide

kubectl -n nvidia-device-plugin describe ds \
  nvidia-device-plugin

kubectl -n nvidia-device-plugin logs \
  ds/nvidia-device-plugin --tail=100
```

### 14.5 GPU Resources Are Missing

```bash
kubectl get nodes -l GPU-Node=true

kubectl get runtimeclass nvidia

kubectl describe node p16v-wsl |
  grep -i nvidia
```

Verify the NVIDIA runtime configuration.

```bash
# Replace "develop" with your actual SSH username.
ssh -t developer@192.0.2.3 '
  sudo grep -i -A 8 nvidia \
    /var/lib/rancher/k3s/agent/etc/containerd/config.toml

  sudo journalctl -u k3s-agent \
    -n 100 --no-pager
'
```

### 14.6 CUDA Pod Remains Pending

Inspect the Pod while it still exists.

```bash
kubectl -n nvidia-device-plugin describe pod \
  cuda-vectoradd-test

kubectl -n nvidia-device-plugin get events \
  --sort-by=.metadata.creationTimestamp
```

Check the following conditions:

- GPU resources already allocated to another workload.
- Incorrect GPU node labels.
- Missing NVIDIA runtime handler.
- Container image download failure.
- GPU worker unavailable.
- Insufficient CPU or memory resources.

### 14.7 Manual Cleanup

Confirm that the remaining Pod belongs to your test
before removing it.

```bash
kubectl -n nvidia-device-plugin delete pod \
  cuda-vectoradd-test --ignore-not-found
```

## 15. References

- [NVIDIA Kubernetes Device Plugin](https://github.com/NVIDIA/k8s-device-plugin)
- [NVIDIA Container Toolkit](https://github.com/NVIDIA/nvidia-container-toolkit)
- [NVIDIA Container Toolkit Installation Guide](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
- [NVIDIA CUDA on WSL](https://docs.nvidia.com/cuda/wsl-user-guide/)
- [K3s Helm Integration](https://docs.k3s.io/helm)
- [K3s Alternative Container Runtimes](https://docs.k3s.io/advanced)
- [Kubernetes GPU Scheduling](https://kubernetes.io/docs/tasks/manage-gpus/scheduling-gpus/)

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
