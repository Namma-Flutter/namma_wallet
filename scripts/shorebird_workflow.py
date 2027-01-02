#!/usr/bin/env python3
"""Review and run a Shorebird release, patch or preview.

  python scripts/shorebird_workflow.py release|patch|preview [--dry-run]

It asks for every choice, shows the command, and runs it only after a yes.
"""

import argparse
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
APP_ID = "com.nammaflutter.nammawallet"
# No store build may ever use this number, so test patches can't reach users.
TEST_BUILD_NUMBER = "900"
FIREBASE_FILES = {
    "android": "android/app/google-services.json",
    "ios": "ios/Runner/GoogleService-Info.plist",
}


class WorkflowError(Exception):
    pass


def select(title, options):
    print(f"\n{title}")
    for index, label in enumerate(options, 1):
        print(f"  {index}. {label}")
    while True:
        answer = input("Enter a number (q to cancel): ").strip()
        if answer.lower() == "q":
            raise EOFError
        if answer.isdecimal() and 1 <= int(answer) <= len(options):
            return list(options)[int(answer) - 1]
        print(f"Enter a number from 1 to {len(options)}.")


def select_platform():
    # Apple's build tools run only on a Mac.
    labels = {"Android": "android"}
    if sys.platform == "darwin":
        labels["iOS"] = "ios"
    return labels[select("Platform", labels)]


def app_version(pubspec):
    match = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$", pubspec, re.MULTILINE)
    if not match:
        raise WorkflowError("Could not read a version such as 0.0.9+16 from pubspec.yaml.")
    return match.groups()


def shorebird_app_id(config):
    match = re.search(r"^app_id:\s*([0-9a-f-]{36})\s*$", config, re.MULTILINE)
    if not match:
        raise WorkflowError("No app_id found in shorebird.yaml.")
    return match.group(1)


def firebase_project(platform, root=ROOT):
    """Returns the Firebase project ID, or stops if the file is missing or wrong."""
    path = root / FIREBASE_FILES[platform]
    try:
        if platform == "android":
            data = json.loads(path.read_text(encoding="utf-8"))
            apps = [c["client_info"]["android_client_info"]["package_name"] for c in data["client"]]
            project = data["project_info"]["project_id"]
        else:
            data = plistlib.loads(path.read_bytes())
            apps, project = [data["BUNDLE_ID"]], data["PROJECT_ID"]
    except FileNotFoundError:
        raise WorkflowError(
            f"{FIREBASE_FILES[platform]} is missing. Download it from the Firebase console."
        ) from None
    except (ValueError, KeyError, TypeError, plistlib.InvalidFileException):
        raise WorkflowError(f"{FIREBASE_FILES[platform]} is not a valid Firebase file.") from None
    if APP_ID not in apps:
        raise WorkflowError(f"{FIREBASE_FILES[platform]} belongs to another app, not {APP_ID}.")
    return project


def shorebird():
    # On Windows, Python can't start the extensionless script next to the .bat file.
    path = shutil.which("shorebird.bat" if sys.platform == "win32" else "shorebird")
    if not path:
        raise WorkflowError("Shorebird was not found. Install it, then open a new terminal.")
    return path


def active_versions(platform, app_id):
    result = subprocess.run(
        [shorebird(), "releases", "list", "--app-id", app_id, "--platform", platform, "--json"],
        cwd=ROOT, stdin=subprocess.DEVNULL, capture_output=True, text=True, encoding="utf-8",
    )
    try:
        payload = json.loads(result.stdout)
        if result.returncode or payload["status"] != "success":
            raise WorkflowError(f"Could not list the releases. {payload['error']['message']}")
        versions = [
            release["version"] for release in payload["data"]["releases"]
            if release["platforms"].get(platform, {}).get("status") == "active"
        ]
    except (ValueError, KeyError, TypeError):
        detail = result.stderr.strip() or result.stdout.strip()
        raise WorkflowError(f"Could not read the release list. {detail}") from None
    if not versions:
        raise WorkflowError(f"No active {platform} release found. Create one first.")
    if not all(re.fullmatch(r"[0-9.]+\+[0-9]+", version) for version in versions):
        raise WorkflowError("Shorebird returned a release version in an unexpected format.")
    return versions


def release_command(platform):
    firebase_project(platform)
    name, number = app_version((ROOT / "pubspec.yaml").read_text(encoding="utf-8"))
    if number == TEST_BUILD_NUMBER:
        raise WorkflowError(f"Build number {TEST_BUILD_NUMBER} is only for tests. Fix pubspec.yaml.")
    test = f"Test   {name}+{TEST_BUILD_NUMBER}, never upload it to a store"
    store = f"Store  {name}+{number}"
    is_test = select("Build for", [test, store]) == test
    version = f"{name}+{TEST_BUILD_NUMBER if is_test else number}"

    command = ["release", platform, f"--build-name={name}", f"--build-number={version.split('+')[1]}"]
    if platform == "android":
        file = "APK" if is_test else "AAB"
        command.append(f"--artifact={file.lower()}")
    else:
        file = "IPA"
        command.append(f"--export-method={'development' if is_test else 'app-store'}")
    return command, {"Release": version, "File": file}


def patch_command(platform, app_id):
    firebase_project(platform)
    version = select("Release to patch", active_versions(platform, app_id))
    tracks = {
        "staging, only for our tests": ["--track=staging"],
        "stable, 10% of phones": ["--track=stable", "--rollout=10"],
        "stable, every phone": ["--track=stable"],
    }
    track = select("Who gets it", tracks)
    command = ["patch", platform, f"--release-version={version}", *tracks[track]]
    return command, {"Release": version, "Who gets it": track}


def preview_command(platform, app_id):
    version = select("Release to open", active_versions(platform, app_id))
    track = select("Track", ["staging", "stable"])
    command = [
        "preview", f"--platform={platform}", f"--app-id={app_id}",
        f"--release-version={version}", f"--track={track}",
    ]
    return command, {"Release": version, "Track": track}


def run(action, dry_run):
    program = shorebird()
    app_id = shorebird_app_id((ROOT / "shorebird.yaml").read_text(encoding="utf-8"))
    platform = select_platform()
    if action == "release":
        command, summary = release_command(platform)
    elif action == "patch":
        command, summary = patch_command(platform, app_id)
    else:
        command, summary = preview_command(platform, app_id)
    if dry_run:
        command.append("--dry-run")
        summary["Dry run"] = "Builds and checks. Publishes nothing."
    if action != "preview":
        # Keeps the whole icon font, so a later patch can use an icon that is new to the app.
        # A release and its patches must use the same setting.
        command += ["--", "--no-tree-shake-icons"]

    print("\nReview your selection")
    for label, value in {"Action": action, "Platform": platform, **summary}.items():
        print(f"  {label:<12} {value}")
    print(f"\nshorebird {' '.join(command)}\n", flush=True)
    if input("Continue? [y/N] ").strip().lower() != "y":
        raise EOFError
    return subprocess.run([program, *command], cwd=ROOT).returncode


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("action", choices=("release", "patch", "preview"))
    parser.add_argument("--dry-run", action="store_true", help="Build and check, but publish nothing.")
    args = parser.parse_args()
    if args.dry_run and args.action == "preview":
        parser.error("--dry-run works with release and patch.")
    try:
        return run(args.action, args.dry_run)
    except (EOFError, KeyboardInterrupt):
        print("\nCancelled.")
        return 130
    except (OSError, WorkflowError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
