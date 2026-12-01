#!/usr/bin/env python3
"""Show browser proxy requests and live UPF traffic without restarting services."""

import json
from pathlib import Path
import shutil
import subprocess
import threading

UE = "oai-pi-ocudu-zmq-lab-nrue-1"


def main():
    processes = []
    try:
        subprocess.run(["sudo", "-v"], check=True)
        tcpdump = shutil.which("tcpdump")
        nsenter = shutil.which("nsenter")
        if not tcpdump or not nsenter:
            raise RuntimeError("Install tcpdump and util-linux on the host")

        upf = json.loads(subprocess.check_output(
            ["sudo", "-n", "docker", "inspect", "upf"], text=True,
        ))[0]
        if not upf["State"]["Running"]:
            raise RuntimeError("UPF is not running")
        pid = str(upf["State"]["Pid"])

        interfaces = json.loads(subprocess.check_output([
            "sudo", "-n", "docker", "exec", UE,
            "ip", "-j", "-4", "addr", "show", "dev", "oaitun_ue1",
        ], text=True))
        addresses = [
            entry["local"]
            for interface in interfaces
            for entry in interface.get("addr_info", [])
            if entry.get("family") == "inet"
        ]
        if len(addresses) != 1:
            raise RuntimeError("Expected exactly one UE tunnel IPv4 address")
        address = addresses[0]

        print("=" * 66)
        print("Raspberry Pi 5 | Android Video over Software 5G")
        print("ReDroid -> Proxy -> OAI UE -> OCUDU -> Open5GS UPF -> Internet")
        print(f"ZeroMQ radio link | UE: {address} | Live requests and packets")
        print("HTTPS payload remains encrypted. Ctrl+C stops monitoring only.")
        print("=" * 66, flush=True)

        commands = [
            ("BROWSER", [
                "sudo", "-n", "docker", "exec",
                "ocudu-browser-demo-browser-proxy-1",
                "tail", "-n", "5", "-F", "/tmp/browser-proxy.log",
            ]),
            ("UPF", [
                "sudo", "-n", nsenter, "-t", pid, "-n",
                tcpdump, "-i", "any", "-nn", "-l", "-s", "160",
                f"(udp port 2152) or (host {address} and tcp port 443)",
            ]),
        ]

        def display(label, process):
            for line in process.stdout:
                print(f"[{label}] {line.rstrip()}", flush=True)

        threads = []
        for label, command in commands:
            process = subprocess.Popen(
                command, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, text=True, errors="replace",
            )
            processes.append(process)
            thread = threading.Thread(
                target=display, args=(label, process), daemon=True,
            )
            thread.start()
            threads.append(thread)

        while any(thread.is_alive() for thread in threads):
            for thread in threads:
                thread.join(timeout=0.2)
    except KeyboardInterrupt:
        pass
    finally:
        for process in processes:
            if process.poll() is None:
                process.terminate()
        for process in processes:
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


if __name__ == "__main__":
    main()
