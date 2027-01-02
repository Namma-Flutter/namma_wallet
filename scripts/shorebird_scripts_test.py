"""Checks for the Shorebird scripts. Run: python scripts/shorebird_scripts_test.py"""

import base64
import contextlib
import io
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).parent))
import shorebird_patch_push as push
import shorebird_workflow as workflow


def quiet():
    return contextlib.redirect_stdout(io.StringIO())


class WorkflowTest(unittest.TestCase):
    def test_reads_the_version_or_stops(self):
        self.assertEqual(workflow.app_version("name: a\nversion: 0.0.9+16\n"), ("0.0.9", "16"))
        with self.assertRaises(workflow.WorkflowError):
            workflow.app_version("version: 0.0.9\n")

    def test_firebase_file_must_exist_and_match_this_app(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for platform, file in workflow.FIREBASE_FILES.items():
                path = root / file
                with self.assertRaisesRegex(workflow.WorkflowError, "missing"):
                    workflow.firebase_project(platform, root)
                path.parent.mkdir(parents=True)
                for app, allowed in ((workflow.APP_ID, True), ("com.other.app", False)):
                    if platform == "android":
                        client = {"client_info": {"android_client_info": {"package_name": app}}}
                        data = {"project_info": {"project_id": "demo"}, "client": [client]}
                        path.write_text(json.dumps(data))
                    else:
                        path.write_bytes(plistlib.dumps({"BUNDLE_ID": app, "PROJECT_ID": "demo"}))
                    if allowed:
                        self.assertEqual(workflow.firebase_project(platform, root), "demo")
                    else:
                        with self.assertRaisesRegex(workflow.WorkflowError, "another app"):
                            workflow.firebase_project(platform, root)

    def run_with(self, action, answers, dry_run=False):
        with (
            mock.patch("builtins.input", side_effect=answers),
            mock.patch.object(workflow, "shorebird", return_value="shorebird"),
            mock.patch.object(workflow, "shorebird_app_id", return_value="id"),
            mock.patch.object(workflow, "app_version", return_value=("0.0.9", "16")),
            mock.patch.object(workflow, "firebase_project", return_value="demo"),
            mock.patch.object(workflow, "active_versions", return_value=["0.0.9+900"]),
            mock.patch.object(workflow.Path, "read_text", return_value=""),
            mock.patch.object(workflow.subprocess, "run") as run,
            quiet(),
        ):
            run.return_value.returncode = 0
            try:
                workflow.run(action, dry_run)
            except EOFError:
                self.assertFalse(run.called)
                return None
            return run.call_args.args[0]

    def test_release_uses_the_test_number_and_an_apk_for_tests(self):
        command = self.run_with("release", ["1", "1", "y"])
        self.assertIn("--build-number=900", command)
        self.assertIn("--artifact=apk", command)

    def test_release_uses_the_real_number_and_an_aab_for_the_store(self):
        command = self.run_with("release", ["1", "2", "y"])
        self.assertIn("--build-number=16", command)
        self.assertIn("--artifact=aab", command)

    def test_patch_always_names_its_track(self):
        for choice, expected in (("1", "staging"), ("2", "stable"), ("3", "stable")):
            command = self.run_with("patch", ["1", "1", choice, "y"], dry_run=True)
            self.assertIn(f"--track={expected}", command)
            self.assertEqual("--rollout=10" in command, choice == "2")
            self.assertLess(command.index("--dry-run"), command.index("--"))

    def test_cancel_runs_nothing(self):
        self.assertIsNone(self.run_with("release", ["1", "2", "n"]))
        self.assertIsNone(self.run_with("patch", ["q"]))


class PushTest(unittest.TestCase):
    def test_push_is_silent_on_both_platforms(self):
        for platform in ("android", "ios"):
            message = push.build_message(platform)
            self.assertEqual(message["topic"], f"shorebird_patch_{platform}")
            self.assertEqual(message["data"], {"type": "shorebird_patch"})
            self.assertNotIn("notification", message)
        self.assertEqual(message["apns"]["payload"]["aps"], {"content-available": 1})

    def test_a_wrong_answer_sends_nothing(self):
        with (
            mock.patch("builtins.input", return_value="yes"),
            mock.patch.object(push, "firebase_project", return_value="demo"),
            mock.patch.object(push, "post") as post,
            quiet(),
            self.assertRaises(EOFError),
        ):
            push.send("android", dry_run=False, urgent=False)
        post.assert_not_called()

    def test_signature_is_valid(self):
        with tempfile.TemporaryDirectory() as folder:
            key, public = Path(folder, "key.pem"), Path(folder, "public.pem")
            new_key = ["genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048"]
            subprocess.run([push.openssl(), *new_key, "-out", str(key)], check=True, capture_output=True)
            subprocess.run(
                [push.openssl(), "pkey", "-in", str(key), "-pubout", "-out", str(public)], check=True
            )
            token = push.signed_request("a@example.com", key.read_text(), now=0)
            unsigned, signature = token.rsplit(".", 1)
            Path(folder, "data").write_text(unsigned)
            Path(folder, "signature").write_bytes(base64.urlsafe_b64decode(signature + "=="))
            verify = ["dgst", "-sha256", "-verify", str(public), "-signature"]
            subprocess.run(
                [push.openssl(), *verify, str(Path(folder, "signature")), str(Path(folder, "data"))],
                check=True, capture_output=True,
            )


if __name__ == "__main__":
    unittest.main()
