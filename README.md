<div align="center">
  <img src="assets/studio/rollfold.png" width="88" alt="Escape app icon showing offset photo cards framing a sunrise">
  <h1>Escape</h1>
  <p><strong>One story. Any length.</strong></p>
  <p>Turn trips, weekends and photo dumps into seamless carousels, scrapbooks and vertical reels.</p>
  <p>
    <a href="https://github.com/Srimi1/scqll/releases/latest"><img src="https://img.shields.io/github/v/release/Srimi1/scqll?label=release&amp;color=1b2545" alt="Latest release"></a>
    <a href="https://github.com/Srimi1/scqll/actions/workflows/ci.yml"><img src="https://github.com/Srimi1/scqll/actions/workflows/ci.yml/badge.svg?branch=main" alt="Build checks"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0-282828" alt="AGPL 3.0 license"></a>
  </p>
  <p><a href="https://github.com/Srimi1/scqll/releases/latest"><strong>Download</strong></a> · <a href="https://github.com/Srimi1/scqll/releases/download/v0.1.0/Rollfold-demo.mp4">Watch 10-second demo</a> · <a href="docs/guide.md">Editing guide</a> · <a href="CONTRIBUTING.md">Contribute</a></p>
</div>

| Magic Fold | Paper Studio | Effects | Collections |
|:---:|:---:|:---:|:---:|
| ![Five-slide sample with the cover locked](docs/images/Magic-Fold-Paper.png) | ![Torn kraft paper with washi tape](docs/images/Paper-Studio.png) | ![Grain and dust with separate intensity controls](docs/images/Effects.png) | ![Scrapbook collection preview](docs/images/Collections.png) |

## Try it in a minute

1. Open **Try Magic Fold** for a 12-photo sample, or choose 2–30 of your own pictures.
2. Pin the cover, pair two photos and tap **Protect focus**. Change the slide count and watch the layout adjust.
3. Select **Paper Studio → Kraft → Torn**. Add washi tape in **Stickers** and layer grain and dust in **Effects**.
4. Use **Swipe check** to review the cuts. Export ordered slides or a vertical reel.

Editing and export work offline with no account, watermark or subscription. Originals stay in the project. Sharing an editable copy includes those originals and any embedded metadata.

## Get Escape

| Platform | Requirement | Installation |
| --- | --- | --- |
| Android | Android 8.0+ · ARM64 | Download the signed APK and SHA-256 checksums from [Releases](https://github.com/Srimi1/scqll/releases/latest). |
| iPhone | iOS 16+ | Build with Flutter and Xcode. A physical iPhone requires your Apple development team. |
| Mac | macOS 14+ | Build locally with Flutter and Xcode. |

## What you can make

- **Adaptive carousels** — resize a story across up to 20 slides. Decorations follow individual photos or stay pinned to a slide.
- **Scrapbook prints** — combine nine paper textures, six frames and 14 sticker types. Set the tear direction, backing, shadow and lettering.
- **Layered portraits** — isolate a subject on device, add an outline, offset the foreground or blur the background.
- **Trips and recaps** — preview eight collections. Group dated photos by month, fill missing dates manually and save a personal style.
- **Finished posts** — export 1080 or 2160 pixel wide JPEGs and PNGs, scrolling video or 1080 × 1920 reels. Exchange editable drafts as independent copies.

See the [editing guide](docs/guide.md) for freeform video editing, draft handoff and limitations. Optional [self-hosting](server/README.md) adds shared layouts, server-side effects and publishing tools.

## Run the app

Use Flutter 3.50.4 with Dart 3.14.4. For Android, install the Android SDK and JDK 21. For Apple platforms, use Xcode on macOS.

```sh
git clone https://github.com/Srimi1/scqll.git
cd scqll
flutter pub get --enforce-lockfile
flutter devices
flutter run
```

<details>
<summary>Platform build commands</summary>

```sh
# Android ARM64
flutter build apk --release --target-platform android-arm64 --split-per-abi

# Apple platforms, on macOS
flutter build ios --simulator --debug
flutter build macos --debug
```

To install your own Android release build, sign the APK with your own key. Use `flutter run` for local development. For iPhone signing, open `ios/Runner.xcworkspace`. The package name and app identifiers retain the original FlowFrame names for draft compatibility.

</details>

## Development

Install uv, Python 3.12 or 3.13, FFmpeg and ffprobe. Run `sh tool/check.sh` for Flutter analysis, app and media tests, Ruff and server tests. The service tests use local fixtures. No publishing account is required.

Start with [CONTRIBUTING.md](CONTRIBUTING.md), the [code of conduct](CODE_OF_CONDUCT.md) and [security policy](SECURITY.md). See [CHANGELOG.md](CHANGELOG.md) for release history.

## License

Escape application and server code use [AGPL-3.0-only](LICENSE). Fonts, models and native dependencies carry their own [notices](NOTICE.md).
