import hashlib
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from scripts import publish_firmware as firmware


@patch.dict(os.environ, GH_REPO="owner/repo")
@patch.object(firmware.time, "sleep")
class FirmwareReleaseTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.assets = self.root / "assets"
        self.assets.mkdir()
        self.files = {}
        for name in ("firmware.bin", "SHA256SUMS", "baseline.part"):
            (self.assets / name).write_bytes(name.encode())
            self.files[name] = dict(name=name, state="uploaded",
                                    digest="sha256:" + hashlib.sha256(name.encode()).hexdigest())
        self.release = dict(id=12, target_commitish="abc", tag_name="current", draft=True)

    def test_resume_rechecks_even_after_last_upload(self, sleep):
        remote = [self.files["firmware.bin"], dict(self.files["SHA256SUMS"], digest="wrong")]
        responses = [self.release] * 7 + [dict(self.release, draft=False)]
        with patch.object(firmware, "api", side_effect=responses) as api, \
             patch.object(firmware, "items", side_effect=[
                 [self.release], remote, *[[self.files["firmware.bin"], self.files["SHA256SUMS"]]] * 5,
                 list(self.files.values())]), patch.object(firmware, "upload") as upload:
            firmware.publish(self.root, "current", "abc")
        calls = [c.args for c in upload.call_args_list]
        self.assertCountEqual(calls, [("current", self.assets / "SHA256SUMS", True)] +
                              [("current", self.assets / "baseline.part", False)] * 6)
        self.assertIn("draft=false", api.call_args.args)

    def test_create_draft_at_workflow_commit_before_upload(self, sleep):
        responses = [self.release] * 3 + [dict(self.release, draft=False)]
        with patch.object(firmware, "api", side_effect=responses) as api, \
             patch.object(firmware, "items", side_effect=[[], [], list(self.files.values())]), \
             patch.object(firmware, "upload") as upload:
            firmware.publish(self.root, "current", "abc")
        self.assertIn("draft=true", api.call_args_list[0].args)
        self.assertIn("target_commitish=abc", api.call_args_list[0].args)
        self.assertEqual(upload.call_count, len(self.files))
        self.assertIn("draft=false", api.call_args.args)

    def test_missing_part_keeps_draft_unpublished(self, sleep):
        with patch.object(firmware, "api", return_value=self.release) as api, \
             patch.object(firmware, "items", side_effect=[
                 [self.release], *[[self.files["firmware.bin"]]] * 7]), patch.object(firmware, "upload"):
            with self.assertRaisesRegex(RuntimeError, "baseline.part"):
                firmware.publish(self.root, "current", "abc")
        self.assertFalse(any("PATCH" in call.args for call in api.call_args_list))

    def test_published_release_is_never_overwritten(self, sleep):
        published = dict(self.release, draft=False)
        with patch.object(firmware, "api", return_value=published), \
             patch.object(firmware, "items", side_effect=[[published], []]), \
             patch.object(firmware, "upload") as upload:
            with self.assertRaisesRegex(RuntimeError, "Unverified"):
                firmware.publish(self.root, "current", "abc")
        upload.assert_not_called()
