#!/usr/bin/env python3
"""Configure and start the browser proxy for an existing OCUDU UE session."""

import ipaddress
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
UE = "oai-pi-ocudu-zmq-lab-nrue-1"
ANDROID = "redroid"
NETWORK = "docker_open5gs_default"


def docker(*args):
    return subprocess.check_output(
        ["sudo", "-n", "docker", *args],
        text=True, timeout=30,
    )


def inspect_running(name):
    item = json.loads(docker("inspect", name))[0]
    if not item["State"]["Running"]:
        raise RuntimeError(f"{name} must already be running")
    return item


def main():
    subprocess.run(["sudo", "-v"], check=True)
    ue = inspect_running(UE)
    android = inspect_running(ANDROID)

    listen = str(ipaddress.IPv4Address(
        ue["NetworkSettings"]["Networks"][NETWORK]["IPAddress"]
    ))
    client = str(ipaddress.IPv4Address(
        android["NetworkSettings"]["Networks"][NETWORK]["IPAddress"]
    ))

    addresses = json.loads(docker(
        "exec", UE, "ip", "-j", "-4", "addr", "show", "dev", "oaitun_ue1"
    ))
    candidates = [
        entry["local"]
        for interface in addresses
        for entry in interface.get("addr_info", [])
        if entry.get("family") == "inet"
    ]
    if len(candidates) != 1:
        raise RuntimeError("Expected exactly one UE tunnel IPv4 address")
    bind = str(ipaddress.IPv4Address(candidates[0]))

    template = ROOT / "deploy/ocudu/config/browser-proxy.conf.example"
    text = template.read_text(encoding="utf-8")
    changes = (
        ("Listen 172.22.0.161\n", f"Listen {listen}\n"),
        ("Bind 192.168.100.2\n", f"Bind {bind}\n"),
        ("Allow 172.22.0.3\n", f"Allow {client}\n"),
        ("Allow 172.22.0.161\n", f"Allow {listen}\n"),
    )
    for old, new in changes:
        if text.count(old) != 1:
            raise RuntimeError(f"Unexpected template setting: {old.strip()}")
        text = text.replace(old, new, 1)

    config = ROOT / "deploy/ocudu/.local/browser-proxy.conf"
    config.parent.mkdir(parents=True, exist_ok=True)
    if config.is_symlink():
        raise RuntimeError("Refusing to overwrite a configuration symlink")

    # Preserve the inode because the existing proxy bind-mounts this file.
    config.write_text(text, encoding="utf-8")

    compose = [
        "sudo", "-n", "docker", "compose", "-p", "ocudu-browser-demo",
        "-f", str(ROOT / "deploy/ocudu/compose.browser-proxy.yaml"),
    ]
    subprocess.run(compose + [
        "up", "-d", "--no-build", "--pull", "never", "browser-proxy",
    ], cwd=ROOT, check=True)
    subprocess.run(compose + ["restart", "browser-proxy"],
                   cwd=ROOT, check=True)

    print(f"Proxy configured: {listen}:8888 -> UE {bind}")
    print(f"Allowed Android client: {client}")
    print("Configure Android routes and its HTTP proxy separately.")
    print("This command does not validate browser access or UPF forwarding.")


if __name__ == "__main__":
    main()
