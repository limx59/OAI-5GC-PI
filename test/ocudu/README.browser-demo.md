# ReDroid browser and video demo over OCUDU

## Demonstrated scope

A ReDroid Android WebView browser accessed Google and played a YouTube
video through an OAI NR UE, an OCUDU gNB and Open5GS on Raspberry Pi 5.
The UE and gNB communicate over ZeroMQ; no physical RF link is involved.

ReDroid runs on the Raspberry Pi. A MacBook displays and controls Android
through an SSH tunnel, ADB and scrcpy.

Browser requests follow this path:

ReDroid -> Tinyproxy -> OAI UE tunnel -> OCUDU gNB -> Open5GS UPF -> Internet

Video downloads follow the reverse path. FlexRIC is a separate E2
control/monitoring component, not a forwarding hop. Live KPM observation
was not validated as part of this browser demo.

## Prerequisites

The existing Open5GS core, OCUDU gNB, OAI UE and ReDroid must already be
running. The OAI UE must have an established PDU session and an
`oaitun_ue1` IPv4 address.

This guide uses the existing `docker_open5gs_default` network and lab
container names. Keep private UE credentials and generated configurations
outside Git.

## Build the local proxy image

Run from the repository root on the Raspberry Pi:

```bash
sudo docker build \
  -t oai-pi-ocudu-browser-proxy:arm64-demo \
  - < docker/ocudu/Dockerfile.browser-proxy
```

The Dockerfile requires the existing local `docker_ueransim:latest` base.
The published proxy image is `limx59/oai-pi-ocudu-browser-proxy:arm64-demo`.
It was pushed to Docker Hub and pulled successfully as `linux/arm64`.

Repository digest:

```text
sha256:17781da307823d70648ec28663f91f9d22b74b63a9801e108498c920ef28ce0b
```

To use the published image without building locally:

```bash
sudo docker pull --platform linux/arm64 \
  limx59/oai-pi-ocudu-browser-proxy:arm64-demo
```

The demo Compose file selects this published tag. Its `pull_policy: never`
requires pulling the image before starting the proxy.

## Start the proxy

```bash
python3 -B test/ocudu/start-browser-demo-proxy.py
```

The script reads the current Docker addresses and UE tunnel address,
generates `deploy/ocudu/.local/browser-proxy.conf` from the public
template, and starts/restarts the Compose proxy. Existing proxy
connections are interrupted.

The proxy shares the OAI UE network namespace and binds outbound
connections to its PDU-session IPv4 address. Re-run the script after
recreating the UE container or changing the session address.

## Android network setup used in the demonstrated run

The observed Docker addresses were:

| Component | Address |
| --- | --- |
| ReDroid bridge interface `eth0` | `172.17.0.2/16` |
| ReDroid core interface `eth1` | `172.22.0.3/24` |
| Proxy / OAI UE Docker address | `172.22.0.161` |
| OAI UE PDU-session address | `192.168.100.2` |
| OCUDU gNB | `172.22.0.160` |
| Open5GS UPF | `172.22.0.8` |

Android had cleared interface addresses during this recovery. The
following runtime repairs were applied after checking the Docker
addresses and confirming policy priorities 9000 and 9001 were available:

```bash
sudo docker exec redroid /system/bin/sh -ec '
  ip -4 addr replace 172.17.0.2/16 dev eth0
  ip -4 addr replace 172.22.0.3/24 dev eth1
  ip -4 route replace 172.17.0.1/32 dev eth0 src 172.17.0.2 table main
  ip -4 route replace 172.22.0.161/32 dev eth1 src 172.22.0.3 table main
  ip -4 rule add priority 9000 to 172.22.0.161/32 lookup main
  ip -4 rule add priority 9001 to 172.17.0.1/32 lookup main
  settings put global http_proxy 172.22.0.161:8888
'
```

These commands document the observed deployment; inspect addresses and
existing policy rules before replay. Skip a rule addition if the exact
rule already exists, and stop if its priority belongs to a different
rule. These runtime changes are not a persistent Android network setup.

ReDroid was recreated using the existing `redroid_data` volume without
the stale host Binder device bind mounts. Do not run two Android
instances against the same data volume. An observed `lmkd` restart issue
remains unresolved; this demo does not establish Android system stability.

## MacBook display and browser control

Forward the Raspberry Pi's loopback-only ADB port. Replace the SSH target
with the address of your Raspberry Pi:

```bash
ssh -N -o ExitOnForwardFailure=yes \
  -o ServerAliveInterval=30 \
  -L 127.0.0.1:15555:127.0.0.1:5555 \
  limx59@RASPBERRY_PI_IP
```

Keep that terminal open. In another MacBook terminal:

```bash
adb connect 127.0.0.1:15555
adb devices -l
scrcpy -s 127.0.0.1:15555 --no-audio
```

Open a website from another MacBook terminal:

```bash
adb -s 127.0.0.1:15555 shell am start \
  -a android.intent.action.VIEW \
  -d 'https://www.google.com' \
  -n org.chromium.webview_shell/.WebViewBrowserActivity
```

A YouTube watch URL can be supplied in place of the Google URL.
Playback requires user interaction and depends on the remote service.
The demonstrated scrcpy command does not forward audio.

## Live traffic display

Install host capture tools if required:

```bash
sudo apt-get update
sudo apt-get install -y tcpdump util-linux
```

Run on the Raspberry Pi:

```bash
python3 -B test/ocudu/monitor-browser-demo.py
```

The monitor shows proxy domain requests, N3 UDP/2152 traffic and the
current UE's HTTPS packets inside the UPF network namespace.
It does not restart services. Ctrl+C stops monitoring.

## Observed validation

- Google loaded in the Android WebView browser.
- A YouTube video played, with proxy connections to `googlevideo.com`.
- Proxy HTTPS sockets used UE source address `192.168.100.2`.
- Source-address routing selected `oaitun_ue1`.
- UPF capture showed OCUDU/UPF UDP/2152 traffic and UE HTTPS traffic.
- Downlink capture included repeated 1396-byte TCP payloads to the UE.
- Stopping the proxy caused a fresh browser request to fail with
  `ERR_PROXY_CONNECTION_FAILED`. The proxy was subsequently restored.

These observations support the demonstrated browser path. Encrypted
packets alone do not identify video content. The negative check does not
prove that all Android applications are prevented from using another
egress path. No general Android egress firewall was established.

This is a functional demo, not a throughput benchmark, a continuous-load
session endurance result, or physical RF validation.
