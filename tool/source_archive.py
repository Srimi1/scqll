"""Create an offline source distribution without machine-specific and generated files."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
patterns = [
    ".gitignore", ".metadata", "README.md", "NOTICE.md", "LICENSE", "analysis_options.yaml",
    "docs/guide.md", "docs/chatgpt-composer.md", ".github/*.md", ".github/ISSUE_TEMPLATE/*", ".github/workflows/*.yml", "docs/images/*.png", "CHANGELOG.md", "SECURITY.md", "CONTRIBUTING.md", "CODE_OF_CONDUCT.md",
    "macos/.gitignore", "macos/Flutter/*.xcconfig", "macos/Runner/**/*", "macos/RunnerTests/*.swift",
    "macos/Runner.xcodeproj/**/*", "macos/Runner.xcworkspace/**/*",
    "pubspec.yaml", "pubspec.lock", "lib/*.dart", "test/*.dart", "assets/u2netp.onnx",
    "assets/studio/*.jpg", "assets/studio/rollfold.png", "assets/studio/PROMPTS.md", "assets/fonts/*/OFL.txt",
    "assets/fonts/*/font.ttf", "tool/*.py", "tool/*.svg", "tool/*.sh",
    "server/*.py", "server/tests/*.py", "server/.env.example", "server/README.md",
    "server/uv.lock", "server/pyproject.toml", "server/Dockerfile", "server/.dockerignore",
    "server/compose.yaml", "android/*.gradle.kts", "android/app/*.gradle.kts",
    "android/.gitignore", "android/gradle.properties", "android/gradle/wrapper/gradle-wrapper.properties",
    "android/app/proguard-rules.pro", "android/app/src/**/*.kt", "android/app/src/**/*.xml",
    "android/app/src/**/*.png", "ios/Runner/**/*", "ios/RunnerTests/*.swift", "ios/.gitignore",
    "ios/Flutter/AppFrameworkInfo.plist", "ios/Flutter/Debug.xcconfig", "ios/Flutter/Release.xcconfig",
    "ios/Runner.xcodeproj/**/*", "ios/Runner.xcworkspace/**/*",
]
out = root / "build" / "Rollfold-source.zip"
out.parent.mkdir(exist_ok=True)
with ZipFile(out, "w", ZIP_DEFLATED) as z:
    for p in sorted({f for pattern in patterns for f in root.glob(pattern)}):
        if not p.is_file() or p.is_symlink() or "xcuserdata" in p.parts:
            continue
        if p.name.startswith(("GeneratedPluginRegistrant", "._", ".DS_Store")):
            continue
        if p.suffix in {".jks", ".keystore", ".mobileprovision", ".p12"}:
            raise ValueError(p)
        z.write(p, Path("Rollfold") / p.relative_to(root))
with ZipFile(out) as z:
    assert z.testzip() is None
    assert all((str(Path.home()) + "/").encode() not in z.read(f) for f in z.namelist())
    print(out, len(z.namelist()), "files")
