import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "scripts"))
from sign_repositories import sha256, sign


class RecipeTests(unittest.TestCase):
    def test_build_inputs_are_independent_of_documentation_and_tests(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for folder in ("config", "scripts", "patches", "tests", ".github/workflows"):
                (root / folder).mkdir(parents=True)
            for name in ("check-sources.sh", "common.sh", "source_inputs.py"):
                shutil.copy(PROJECT / "scripts" / name, root / "scripts")
            for name in ("feeds.list", "external-packages.list"):
                shutil.copy(PROJECT / "config" / name, root / "config")
            subprocess.run(["git", "init", "-q", root], check=True)
            env = dict(os.environ, GITHUB_REPOSITORY="example/ci", GITHUB_WORKSPACE=str(root),
                       GITHUB_OUTPUT=str(root / "output"), PREVIOUS_SOURCE_STATE=str(root / "previous"))
            # Only remote refs are fixed. Exercise the actual Git tree and state comparison.
            script = """
git() {
    if [[ $1 == ls-remote ]]; then printf '%040d\\tHEAD\\n' 1; else command git "$@"; fi
}
export -f git
bash scripts/check-sources.sh
"""
            for name, expected in (("README.md", True), ("README.md", False), ("tests/test.py", False),
                                   ("config/public-key.pem", True), ("patches/device.patch", True),
                                   ("scripts/build.sh", True), (".github/workflows/build.yml", True)):
                with self.subTest(name=name):
                    with (root / name).open("a") as stream:
                        stream.write("change\n")
                    subprocess.run(["git", "add", "README.md", "config", "patches", "scripts",
                                    "tests", ".github"], cwd=root, check=True)
                    subprocess.run(["git", "-c", "user.name=Test", "-c", "user.email=test@example.com",
                                    "commit", "-qm", name], cwd=root, check=True)
                    (root / "output").write_text("")
                    subprocess.run(["bash", "-c", script], cwd=root, env=env, check=True, capture_output=True)
                    self.assertIn(f"should_build={str(expected).lower()}\n", (root / "output").read_text())
                    shutil.copy(root / "source-state.txt", root / "previous")


class SigningTests(unittest.TestCase):
    def test_build_keys_are_disposable_and_not_installed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            makefile = root / "package/base-files/Makefile"
            makefile.parent.mkdir(parents=True)
            makefile.write_text("\t$(CP) $(BUILD_KEY_APK_PUB) $(1)/etc/apk/keys/\n")
            for attempt in range(2):
                subprocess.run(["bash", PROJECT / "scripts/prepare-build-keys.sh", root],
                               env=dict(os.environ, GITHUB_WORKSPACE=str(PROJECT)), check=True)
                if not attempt:
                    first = (root / "public-key.pem").read_bytes()
                    (root / "private-key.pem").unlink()
            self.assertEqual(first, (root / "build-keys/baseline.pem").read_bytes())
            self.assertNotEqual(first, (root / "public-key.pem").read_bytes())
            self.assertIn("release-keys/public-key.pem", makefile.read_text())
            self.assertNotIn("BUILD_KEY_APK_PUB", makefile.read_text())
            self.assertEqual((root / "release-keys/public-key.pem").read_bytes(),
                             (PROJECT / "config/public-key.pem").read_bytes())

    @unittest.skipUnless(os.getenv("APK_STATIC"), "requires the pinned apk.static")
    def test_resign_mixed_baseline_and_current_packages(self):
        apk = Path(os.environ["APK_STATIC"]).resolve()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            pages = root / "pages"
            pages.mkdir()
            keys = root / "build-keys"
            keys.mkdir()
            for name in ("baseline", "current", "release"):
                subprocess.run(["openssl", "ecparam", "-name", "prime256v1", "-genkey",
                                "-noout", "-out", root / name], check=True)
                public = pages / "public-key.pem" if name == "release" else keys / (name + ".pem")
                subprocess.run(["openssl", "ec", "-in", root / name, "-pubout", "-out", public], check=True)
            entries = []
            for repo in ("target", "kmods", "custom"):
                folder = pages / repo
                folder.mkdir()
                for name in ("baseline", "current"):
                    subprocess.run([apk, "mkpkg", "-I", "name:" + name, "-I", "version:1-r0",
                                    "-I", "arch:noarch", "--sign-key", root / name,
                                    "-o", folder / (name + "-1-r0.apk")], check=True)
                index = folder / "packages.adb"
                subprocess.run([apk, "mkndx", "--keys-dir", keys, "--sign-key", root / "current",
                                "-o", index, *folder.glob("*.apk")], check=True)
                entries.append({"path": f"{repo}/packages.adb", "sha256": sha256(index)})
            manifest = pages / "repositories.json"
            manifest.write_text(json.dumps({"public_key_sha256": sha256(public), "repositories": entries}))
            with patch.dict(os.environ, APK_SIGNING_KEY=(root / "baseline").read_text()):
                with self.assertRaisesRegex(ValueError, "does not match"):
                    sign(apk, root, public)
            with patch.dict(os.environ, APK_SIGNING_KEY=(root / "release").read_text()):
                sign(apk, root, public)
            for entry in json.loads(manifest.read_text())["repositories"]:
                index = pages / entry["path"]
                self.assertEqual(entry["sha256"], sha256(index))
                for item in [index, *index.parent.glob("*.apk")]:
                    result = subprocess.run([apk, "verify", "--keys-dir", keys, item], capture_output=True)
                    self.assertNotEqual(result.returncode, 0)
