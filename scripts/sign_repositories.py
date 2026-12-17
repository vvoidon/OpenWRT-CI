"""Replace temporary APK signatures on a fresh runner, preserving validated metadata."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from repository_policy import command, read_index


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def contents(apk, index):
    packages = read_index(apk, index)
    for package in packages.values():
        # ECDSA signatures vary in length. The payload hashes must not change.
        package.pop("file-size", None)
    return packages


def sign(apk, staging, public):
    secret = os.environ.pop("APK_SIGNING_KEY")
    if any(p.is_symlink() for p in staging.rglob("*")):
        raise ValueError("Links are not permitted in signing inputs")
    pages = staging / "pages"
    build_keys = staging / "build-keys"
    manifest = pages / "repositories.json"
    metadata = json.loads(manifest.read_text())
    if (pages / "public-key.pem").read_bytes() != public.read_bytes() or sha256(public) != metadata["public_key_sha256"]:
        raise ValueError("Unexpected release public key")
    indices = {p.relative_to(pages).as_posix(): p for p in pages.rglob("packages.adb")}
    entries = metadata["repositories"]
    if len(indices) != 3 or sorted(indices) != sorted(entry["path"] for entry in entries):
        raise ValueError("Unexpected repository layout")
    if any(p.parent / "packages.adb" not in indices.values() for p in pages.rglob("*.apk")):
        raise ValueError("APK outside a repository")

    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        key = work / "private-key.pem"
        key.touch(mode=0o600, exist_ok=False)
        key.write_text(secret)
        if subprocess.check_output(["openssl", "ec", "-in", key, "-pubout"]) != public.read_bytes():
            raise ValueError("APK_SIGNING_KEY does not match config/public-key.pem")
        keys = work / "keys"
        keys.mkdir()
        (keys / "public-key.pem").write_bytes(public.read_bytes())
        for entry in entries:
            index = indices[entry["path"]]
            if sha256(index) != entry["sha256"]:
                raise ValueError("Staged APK index checksum mismatch")
            files = sorted(index.parent.glob("*.apk"))
            if not files:
                raise ValueError("Empty APK repository")
            command([apk, "verify", "--keys-dir", build_keys, index, *files])
            before = contents(apk, index)
            # adbsign discards trust together with the old signature when
            # resetting it. Verify separately on both sides of this operation.
            command([apk, "adbsign", "--allow-untrusted", "--reset-signatures", "--sign-key", key, *files])
            command([apk, "mkndx", "--keys-dir", keys, "--sign-key", key, "--output", index, *files])
            command([apk, "verify", "--keys-dir", keys, index, *files])
            if len(before) != len(files) or contents(apk, index) != before:
                raise ValueError(f"Package metadata changed during signing: {index}")
            entry["sha256"] = sha256(index)
    if sum(p.stat().st_size for p in pages.rglob("*")) >= 1_000_000_000:
        raise ValueError("Signed Pages artifact exceeds size limit")
    manifest.write_text(json.dumps(metadata, indent=2) + "\n")


if __name__ == "__main__":
    sign(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(),
         Path(__file__).resolve().parents[1] / "config/public-key.pem")
