"""Verify an Escape release against the checkout, source archive and signed APK."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
PACKAGE_ID = "studio.flowframe.flowframe"
VERSION = re.compile(r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?)\+([0-9]+)\s*$", re.M)


def read_command(*command):
    return subprocess.check_output(command, cwd=ROOT, text=True)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def version_from(manifest):
    version = VERSION.search(manifest)
    require(version is not None, "pubspec.yaml must contain an explicit version and build number.")
    return version[1], int(version[2])


def apk_metadata(aapt, apk):
    badging = read_command(aapt, "dump", "badging", str(apk.resolve()))
    package = re.search(r"^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging, re.M)
    require(package is not None, f"Cannot read the APK version: {apk.name}")
    return package[1], int(package[2]), package[3]


def fingerprints(apksigner, apk):
    result = read_command(apksigner, "verify", "--print-certs", str(apk.resolve()))
    certs = sorted(re.findall(r"certificate SHA-256 digest: ([a-fA-F0-9]{64})", result))
    require(bool(certs), f"No verified signing certificate: {apk.name}")
    return certs


def file_hash(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--previous", required=True, help="The previous stable tag")
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--apk", type=Path, required=True)
    parser.add_argument("--previous-apk", type=Path, required=True)
    parser.add_argument("--aapt", required=True)
    parser.add_argument("--apksigner", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    require(
        not read_command("git", "status", "--porcelain", "--untracked-files=no").strip(),
        "Release checkout has uncommitted tracked changes.",
    )
    commit = read_command("git", "rev-parse", "HEAD").strip()
    version, build = version_from(read_command("git", "show", "HEAD:pubspec.yaml"))
    require(args.tag == f"v{version}", "Release tag and pubspec.yaml version differ.")
    previous_ref = f"refs/tags/{args.previous}"
    previous = read_command("git", "rev-parse", f"{previous_ref}^{{commit}}").strip()
    previous_version, previous_build = version_from(
        read_command("git", "show", f"{previous}:pubspec.yaml")
    )
    require(commit != previous and build > previous_build, "Use a new commit and increase the build number.")
    subprocess.run(["git", "merge-base", "--is-ancestor", previous, commit], cwd=ROOT, check=True)

    with ZipFile(args.source) as archive:
        require(archive.comment.decode().strip() == commit, "Source archive came from a different commit.")
        manifest = archive.read(f"Escape-{version}/pubspec.yaml").decode()
        require(version_from(manifest) == (version, build), "Source archive version does not match.")

    package, code, apk_version = apk_metadata(args.aapt, args.apk)
    old_package, old_code, old_version = apk_metadata(args.aapt, args.previous_apk)
    require(
        package == old_package == PACKAGE_ID and apk_version == version
        and old_version == previous_version and code > old_code and code in {build, 2000 + build},
        "APK identity, version, build number or upgrade order does not match.",
    )
    certs = fingerprints(args.apksigner, args.apk)
    require(certs == fingerprints(args.apksigner, args.previous_apk), "APK uses a different signing certificate.")
    with ZipFile(args.apk) as archive:
        bundled = archive.read("assets/flutter_assets/pubspec.yaml").decode()
        require(version_from(bundled) == (version, build), "In-app About version does not match.")

    output = {
        "tag": args.tag,
        "version": version,
        "build": build,
        "commit": commit,
        "channel": "prerelease" if "-" in version else "stable",
        "previous_stable": {"tag": args.previous, "commit": previous},
        "android": {"package": package, "version_code": code, "signing_sha256": certs},
        "sha256": {asset.name: file_hash(asset) for asset in (args.apk, args.source)},
    }
    with args.output.open("x", encoding="utf-8") as stream:
        json.dump(output, stream, indent=2)
        stream.write("\n")
    print(f"Verified {args.tag} from {commit} (Android version code {code})")


if __name__ == "__main__":
    main()
