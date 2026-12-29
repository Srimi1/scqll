"""Create an offline source distribution without machine-specific and generated files."""
import argparse
import fnmatch
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

root = Path(__file__).resolve().parents[1]
patterns = [
    ".gitignore", ".metadata", "README.md", "NOTICE.md", "LICENSE", "analysis_options.yaml",
    "docs/guide.md", "docs/chatgpt-composer.md", "docs/releasing.md", ".github/*.md", ".github/ISSUE_TEMPLATE/*", ".github/workflows/*.yml", "docs/images/*.png", "CHANGELOG.md", "SECURITY.md", "CONTRIBUTING.md", "CODE_OF_CONDUCT.md",
    "macos/.gitignore", "macos/Flutter/*.xcconfig", "macos/Runner/*.swift", "macos/Runner/*.plist",
    "macos/Runner/*.entitlements", "macos/Runner/*.xib", "macos/Runner/Configs/*.xcconfig",
    "macos/Runner/Assets.xcassets/*.json", "macos/Runner/Assets.xcassets/*.png", "macos/RunnerTests/*.swift",
    "macos/Runner.xcodeproj/*.pbxproj", "macos/Runner.xcodeproj/*.xcscheme",
    "macos/Runner.xcodeproj/*/Package.resolved", "macos/Runner.xcworkspace/*/Package.resolved",
    "macos/Runner.xcworkspace/contents.xcworkspacedata",
    "pubspec.yaml", "pubspec.lock", "lib/*.dart", "test/*.dart", "assets/u2netp.onnx",
    "assets/studio/*.jpg", "assets/studio/rollfold.png", "assets/studio/PROMPTS.md", "assets/fonts/*/OFL.txt",
    "assets/fonts/*/font.ttf", "tool/*.py", "tool/*.svg", "tool/*.sh",
    "server/*.py", "server/tests/*.py", "server/.env.example", "server/README.md",
    "server/uv.lock", "server/pyproject.toml", "server/Dockerfile", "server/.dockerignore",
    "server/compose.yaml", "server/nginx.rollfold.conf.example", "android/*.gradle.kts", "android/app/*.gradle.kts",
    "android/.gitignore", "android/gradle.properties", "android/gradle/wrapper/gradle-wrapper.properties",
    "android/app/proguard-rules.pro", "android/app/src/**/*.kt", "android/app/src/**/*.xml",
    "android/app/src/**/*.png", "ios/Runner/*.swift", "ios/Runner/*.h",
    "ios/Runner/*.storyboard", "ios/Runner/*.plist", "ios/Runner/*.entitlements",
    "ios/Runner/Assets.xcassets/*.png", "ios/Runner/Assets.xcassets/*.json",
    "ios/RunnerTests/*.swift", "ios/.gitignore",
    "ios/Flutter/AppFrameworkInfo.plist", "ios/Flutter/Debug.xcconfig", "ios/Flutter/Release.xcconfig",
    "ios/Runner.xcodeproj/*.pbxproj", "ios/Runner.xcodeproj/*.xcscheme",
    "ios/Runner.xcodeproj/*/Package.resolved", "ios/Runner.xcworkspace/*/Package.resolved",
    "ios/Runner.xcworkspace/contents.xcworkspacedata",
]

PRIVATE_EXTENSIONS = {
    ".pem", ".key", ".p8", ".p12", ".jks", ".keystore",
    ".mobileprovision", ".provisionprofile", ".sqlite", ".db", ".rollfold",
}
PRIVATE_DIRS = {"xcuserdata", "ephemeral", "Pods", ".symlinks", "DerivedData"}


def git(*args):
    return subprocess.check_output(["git", "-C", str(root), *args])


def tracked_sources(commit):
    for entry in git("ls-tree", "-r", "-z", commit).split(b"\x00"):
        if not entry:
            continue
        metadata, raw_path = entry.split(b"\t", 1)
        mode, _, _ = metadata.split()
        name = raw_path.decode()
        if not any(fnmatch.fnmatchcase(name, pattern) for pattern in patterns):
            continue
        path = Path(name)
        if (
            mode not in {b"100644", b"100755"}
            or path.suffix.lower() in PRIVATE_EXTENSIONS
            or PRIVATE_DIRS.intersection(path.parts)
            or (path.name.startswith(".env") and name != "server/.env.example")
        ):
            raise ValueError(f"Unsafe source candidate: {name}")
        if not path.name.startswith("GeneratedPluginRegistrant"):
            yield name


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", default="HEAD", help="Commit or tag to archive")
    parser.add_argument("--prefix", default="Rollfold", help="Top-level archive directory")
    parser.add_argument("--output", type=Path, default=root / "build/Rollfold-source.zip")
    parser.add_argument("--require-secret-scan", action="store_true")
    args = parser.parse_args()
    if not args.prefix or args.prefix in {".", ".."} or not all(
        char.isascii() and (char.isalnum() or char in "-_.") for char in args.prefix
    ):
        raise SystemExit("Choose a simple top-level directory name.")
    commit = git("rev-parse", "--verify", "--end-of-options", f"{args.ref}^{{commit}}").decode().strip()
    sources = list(tracked_sources(commit))
    if not {"lib/main.dart", "pubspec.yaml", "LICENSE"}.issubset(sources):
        raise SystemExit("Required project files are missing at the selected commit.")
    scanner = shutil.which("gitleaks")
    if args.require_secret_scan and scanner is None:
        raise SystemExit("Install gitleaks to verify release source.")
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".rollfold-archive-", dir=output.parent) as temp:
        archive = Path(temp) / "source.zip"
        subprocess.run(
            ["git", "-C", str(root), "archive", "--format=zip", f"--prefix={args.prefix}/",
             f"--output={archive}", commit, "--", *sources],
            check=True,
        )
        with ZipFile(archive) as z:
            expected = {f"{args.prefix}/{path}" for path in sources}
            actual = {member.filename for member in z.infolist() if not member.is_dir()}
            if actual != expected or z.testzip() is not None:
                raise SystemExit("Source archive does not match its verified file list.")
            home = (str(Path.home()) + "/").encode()
            if any(home in z.read(member) for member in actual):
                raise SystemExit("Source archive contains an absolute home path.")
            if scanner:
                extracted = Path(temp) / "review"
                z.extractall(extracted)
                subprocess.run(
                    [scanner, "dir", "--no-banner", "--redact", str(extracted)],
                    check=True,
                )
        archive.replace(output)
    print(f"{output} · {len(sources)} files from {commit[:12]}")


if __name__ == "__main__":
    main()
