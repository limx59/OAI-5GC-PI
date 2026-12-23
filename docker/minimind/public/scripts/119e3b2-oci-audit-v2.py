import hashlib
import json
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

PINS = {
    "model-weightless-v1":
        "sha256:9debc02a582c818f1f89e5e341ae1bf6dd920d4963e97dd7b0b25c4997fd63d3",
    "agent-weightless-v1":
        "sha256:7be6e7a8751137183196a0043a52dea51f3b2d462026e1b11a90caa4abbc9dda",
    "inference-gpu-nvidia-cu132-weightless-v1":
        "sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b",
}

LOCAL = "minimind-public-local"
PUBLIC = "docker.io/limx59/oai-ai-minimind-public"

def require(ok, msg):
    if not ok:
        raise SystemExit("STOP | " + msg)

def image_id(ref):
    return subprocess.check_output(
        ["docker", "image", "inspect", "--format", "{{.Id}}", ref],
        text=True
    ).strip()

def audit(tag, pin, work):
    ref = LOCAL + ":" + tag

    require(image_id(ref) == pin, "Image identity mismatch")

    archive = work / (tag + ".tar")

    require(not archive.exists() and not archive.is_symlink(),
            "Existing archive preserved")

    print("Exporting", ref, flush=True)

    with archive.open("xb") as out:
        subprocess.run(
            ["docker", "image", "save", ref],
            stdout=out,
            check=True
        )

    print("Archive bytes:", archive.stat().st_size, flush=True)

    with tarfile.open(archive, "r:") as tar:
        table = {}

        for member in tar:
            if member.isdir():
                continue

            name = member.name.removeprefix("./")

            require(member.isfile(), "Unexpected archive entry type")
            require(not name.startswith("/") and ".." not in name.split("/"),
                    "Unsafe archive path")
            require(name not in table, "Duplicate archive entry")

            table[name] = member

        seen = set()
        descriptors = {}
        layers = set()
        configs = set()
        proofs = set()
        manifests = set()

        def read_json(name):
            require(name in table, "Missing JSON object")
            require(table[name].size <= 64 * 1024 * 1024,
                    "Oversized JSON object")

            with tar.extractfile(table[name]) as f:
                return json.load(f)

        def walk(desc):
            dg = desc["digest"]
            typ = desc["mediaType"]
            size = desc["size"]

            require(re.fullmatch(r"sha256:[0-9a-f]{64}", dg),
                    "Invalid descriptor digest")

            name = "blobs/sha256/" + dg[7:]

            require(name in table, "Missing OCI blob")
            require(table[name].size == size, "Blob size mismatch")

            if dg in seen:
                require(descriptors[dg] == (typ, size),
                        "Inconsistent descriptor")
                return

            with tar.extractfile(table[name]) as f:
                actual = hashlib.file_digest(f, "sha256").hexdigest()

            require(actual == dg[7:], "Blob digest mismatch")

            seen.add(dg)
            descriptors[dg] = (typ, size)

            print("Verified blob", dg, typ, size, flush=True)

            if typ in (
                "application/vnd.oci.image.index.v1+json",
                "application/vnd.docker.distribution.manifest.list.v2+json",
            ):
                obj = read_json(name)

                for child in obj["manifests"]:
                    walk(child)

            elif typ in (
                "application/vnd.oci.image.manifest.v1+json",
                "application/vnd.docker.distribution.manifest.v2+json",
            ):
                manifests.add(dg)
                obj = read_json(name)

                walk(obj["config"])

                for child in obj["layers"]:
                    walk(child)

            elif typ in (
                "application/vnd.oci.image.config.v1+json",
                "application/vnd.docker.container.image.v1+json",
            ):
                read_json(name)
                configs.add(dg)

            elif typ == "application/vnd.oci.empty.v1+json":
                require(size == 2, "Invalid OCI empty config size")
                require(
                    dg == "sha256:" + hashlib.sha256(b"{}").hexdigest(),
                    "Invalid OCI empty config digest"
                )
                require(read_json(name) == {}, "Invalid OCI empty config")
                print("OCI empty config verified", flush=True)

            elif typ.startswith("application/vnd.in-toto+json"):
                obj = read_json(name)
                require("predicateType" in obj, "Invalid attestation")
                proofs.add(dg)

            elif (
                typ.startswith("application/vnd.oci.image.layer.v1.tar")
                or typ.startswith("application/vnd.docker.image.rootfs.diff.tar")
            ):
                layers.add(dg)

            else:
                raise SystemExit("STOP | Unsupported OCI media type")

        index = read_json("index.json")

        require(
            [d["digest"] for d in index["manifests"]] == [pin],
            "Exported index identity mismatch"
        )

        for desc in index["manifests"]:
            walk(desc)

        expected = {"blobs/sha256/" + d[7:] for d in seen}

        actual = {name for name in table if name.startswith("blobs/")}

        require(expected == actual, "Unreferenced or unread OCI blobs")

        extra = set(table) - actual - {
            "index.json", "manifest.json", "oci-layout", "repositories"
        }

        require(not extra, "Unexpected outer archive files")
        require(layers and configs and manifests, "Incomplete OCI coverage")
        require(proofs, "Missing attestation coverage")

        result = {
            "local_ref": ref,
            "public_ref": PUBLIC + ":" + tag,
            "image_id": pin,
            "archive_bytes": archive.stat().st_size,
            "verified_blobs": len(seen),
            "layers": len(layers),
            "configs": len(configs),
            "manifests": len(manifests),
            "attestations": len(proofs),
            "content_scan_complete": False,
            "release": False,
        }

    require(image_id(ref) == pin, "Image changed during audit")

    print(json.dumps(result, indent=2), flush=True)

    return result

def main():
    require(len(sys.argv) == 2, "Missing audit directory")

    work = Path(sys.argv[1])

    require(work.is_dir() and not work.is_symlink(),
            "Invalid audit directory")

    require(shutil.disk_usage(work).free >= 32 * 1024**3,
            "Insufficient audit storage")

    for tag, pin in PINS.items():
        require(image_id(LOCAL + ":" + tag) == pin,
                "Candidate image mismatch")

    results = []

    for tag, pin in PINS.items():
        results.append(audit(tag, pin, work))

    report = work / "oci-audit.json"

    with report.open("x") as f:
        json.dump({
            "repository": PUBLIC,
            "images": results,
            "oci_integrity": "PASS",
            "content_scan": "PENDING",
            "release": False,
        }, f, indent=2)
        f.write("\n")

    print("STEP 119e.3b.3 OCI V2 PASS | 3/3 | CONTENT SCAN PENDING | HOLD")

if __name__ == "__main__":
    main()
