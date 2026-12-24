"""Resume a firmware draft and verify every GitHub asset before publishing."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor


def api(endpoint, *args):
    return json.loads(subprocess.check_output(["gh", "api", endpoint, *args]))


def items(endpoint):
    for page in api(endpoint + "?per_page=100", "--paginate", "--slurp"):
        yield from page


def upload(tag, path, replace):
    command = ["gh", "release", "upload", tag, str(path)]
    if replace:
        command.append("--clobber")
    if subprocess.run(command).returncode:
        print(f"::warning::Upload failed for {path.name}, checking GitHub again", flush=True)


def publish(root, tag, sha):
    releases = f"repos/{os.environ['GH_REPO']}/releases"
    assets = root / "assets"
    expected = {}
    for path in sorted(assets.iterdir()):
        with path.open("rb") as stream:
            expected[path.name] = "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest()
    if "SHA256SUMS" not in expected or not any(name.endswith(".bin") for name in expected):
        raise ValueError("Incomplete firmware artifact")

    endpoint = None
    # One initial upload, five retries, then a read-back even after a lost response.
    for attempt in range(7):
        if attempt:
            time.sleep(2 ** attempt)
        try:
            if endpoint is None:
                matches = [r for r in items(releases) if r["tag_name"] == tag]
                if len(matches) > 1:
                    raise ValueError(f"Multiple releases for {tag}")
                if not matches and attempt == 6:
                    break
                release = matches[0] if matches else api(
                    releases, "-f", f"tag_name={tag}", "-f", f"name={tag}",
                    "-f", f"target_commitish={sha}", "-F", "draft=true",
                    "-F", f"body=@{root / 'body.md'}")
                endpoint = f"{releases}/{release['id']}"
            info = api(endpoint)
            if info["tag_name"] != tag or info["target_commitish"] != sha:
                raise ValueError(f"Release identity changed for {tag}")
            remote = {a["name"]: a for a in items(endpoint + "/assets")}
            if remote.keys() - expected.keys():
                raise ValueError(f"Unexpected assets on {tag}: {remote.keys() - expected.keys()}")
            pending = [name for name, digest in expected.items()
                       if remote.get(name, {}).get("state") != "uploaded"
                       or remote[name].get("digest") != digest]
            if not pending:
                if info["draft"]:
                    result = api(endpoint, "-X", "PATCH", "-F", "draft=false", "-f", "make_latest=true")
                    if result["draft"] or result["tag_name"] != tag:
                        raise RuntimeError(f"GitHub did not publish {tag}")
                print(f"Verified {len(expected)} SHA-256 digests for {tag}")
                return
            if not info["draft"] or attempt == 6:
                raise RuntimeError(f"Unverified assets for {tag}: {pending}")
            print(f"Upload round {attempt + 1}, {len(pending)} assets pending", flush=True)
            with ThreadPoolExecutor(max_workers=2) as pool:
                jobs = [pool.submit(upload, tag, assets / name, name in remote) for name in pending]
                for job in jobs:
                    job.result()
        except subprocess.CalledProcessError as error:
            print(f"::warning::GitHub API request failed ({error.returncode})", flush=True)
    raise RuntimeError(f"Could not verify release {tag}")


if __name__ == "__main__":
    publish(Path(sys.argv[1]), os.environ["RELEASE_TAG"], os.environ["GITHUB_SHA"])
