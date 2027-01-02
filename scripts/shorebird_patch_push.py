#!/usr/bin/env python3
"""Tell installed apps to download the latest Shorebird patch.

  python scripts/shorebird_patch_push.py android|ios [--dry-run] [--urgent]

Run it once, after the patch has reached every phone. Users see no notification.
"""

import argparse
import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

from shorebird_workflow import WorkflowError, firebase_project

# A service account key that may only send Firebase messages. Never put it in this repo.
KEY_FILE = Path.home() / ".config" / "namma-wallet" / "fcm-push.json"
TOKEN_URL = "https://oauth2.googleapis.com/token"


def openssl():
    path = shutil.which("openssl")
    git = shutil.which("git")
    if not path and sys.platform == "win32" and git:
        # Git for Windows brings its own copy, which is not on PATH.
        bundled = Path(git).parents[1] / "usr" / "bin" / "openssl.exe"
        path = str(bundled) if bundled.is_file() else None
    if not path:
        raise WorkflowError("openssl was not found.")
    return path


def encode(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def sign(data, private_key):
    # Only this user can read the temporary folder, and it is deleted right away.
    with tempfile.TemporaryDirectory() as folder:
        key, unsigned = Path(folder, "key.pem"), Path(folder, "data")
        key.write_text(private_key, encoding="utf-8")
        unsigned.write_bytes(data)
        result = subprocess.run(
            [openssl(), "dgst", "-sha256", "-sign", str(key), str(unsigned)], capture_output=True
        )
    if result.returncode or not result.stdout:
        raise WorkflowError("Could not sign with the service account key.")
    return result.stdout


def signed_request(email, private_key, now):
    header = {"alg": "RS256", "typ": "JWT"}
    claims = {
        "iss": email,
        "scope": "https://www.googleapis.com/auth/firebase.messaging",
        "aud": TOKEN_URL,
        "iat": now,
        "exp": now + 600,
    }
    unsigned = b".".join(encode(json.dumps(part).encode()) for part in (header, claims))
    return (unsigned + b"." + encode(sign(unsigned, private_key))).decode()


def post(url, body, headers):
    request = urllib.request.Request(url, data=body, headers=headers, method="POST")
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def access_token(project):
    try:
        if os.name == "posix" and KEY_FILE.stat().st_mode & 0o077:
            raise WorkflowError(f"Other users can read the key. Run: chmod 600 {KEY_FILE}")
        key = json.loads(KEY_FILE.read_text(encoding="utf-8"))
        email, private_key, key_project = key["client_email"], key["private_key"], key["project_id"]
    except (OSError, ValueError, KeyError, TypeError):
        raise WorkflowError(f"Could not read the service account key at {KEY_FILE}.") from None
    if key_project != project:
        raise WorkflowError("The service account key belongs to another Firebase project.")
    body = urllib.parse.urlencode({
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
        "assertion": signed_request(email, private_key, int(time.time())),
    }).encode()
    try:
        return post(TOKEN_URL, body, {})["access_token"]
    except urllib.error.HTTPError as error:
        raise WorkflowError(f"Google refused the service account key (HTTP {error.code}).") from None


def build_message(platform, urgent=False):
    # The topic and type must match lib/src/common/services/app_update/patch_push_service.dart.
    # There is no "notification" block, so the phone shows nothing.
    message = {"topic": f"shorebird_patch_{platform}", "data": {"type": "shorebird_patch"}}
    if platform == "android":
        message["android"] = {
            "priority": "HIGH" if urgent else "NORMAL",
            "ttl": "86400s",
            "collapse_key": "shorebird_patch",
        }
    else:
        # Apple accepts only priority 5 for a background push.
        message["apns"] = {
            "headers": {
                "apns-push-type": "background",
                "apns-priority": "5",
                "apns-collapse-id": "shorebird_patch",
            },
            "payload": {"aps": {"content-available": 1}},
        }
    return message


def send(platform, dry_run, urgent):
    project = firebase_project(platform)
    message = build_message(platform, urgent)
    print(json.dumps(message, indent=2))
    if dry_run:
        print("Dry run: Firebase checks the message but does not deliver it.")
    elif input(f'This reaches EVERY {platform} install. Type "{platform}" to send: ').strip() != platform:
        raise EOFError
    body = json.dumps({"validate_only": dry_run, "message": message}).encode()
    headers = {"Authorization": f"Bearer {access_token(project)}", "Content-Type": "application/json"}
    url = f"https://fcm.googleapis.com/v1/projects/{project}/messages:send"
    try:
        post(url, body, headers)
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        raise WorkflowError(f"Nothing was sent (HTTP {error.code}).\n{detail}") from None
    print("Dry run passed. Nothing was sent." if dry_run else "Sent.")


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("platform", choices=("android", "ios"))
    parser.add_argument("--dry-run", action="store_true", help="Check the message, but send nothing.")
    parser.add_argument("--urgent", action="store_true", help="Android only: also wakes sleeping phones.")
    args = parser.parse_args()
    if args.urgent and args.platform == "ios":
        parser.error("--urgent works only with android.")
    try:
        send(args.platform, args.dry_run, args.urgent)
    except (EOFError, KeyboardInterrupt):
        sys.exit("\nCancelled. Nothing was sent.")
    except urllib.error.URLError as error:
        sys.exit(f"Error: network problem, the push may not have been sent: {error.reason}")
    except (OSError, WorkflowError) as error:
        sys.exit(f"Error: {error}")


if __name__ == "__main__":
    main()
