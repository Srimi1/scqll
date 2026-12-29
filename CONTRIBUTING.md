# Contributing to Escape

Use the [issue templates](https://github.com/Srimi1/scqll/issues/new/choose) to report bugs and discuss changes. For security issues follow [SECURITY.md](SECURITY.md). Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Local development

1. Fork the repository, clone your fork and create a focused branch from `main`.
2. Follow the [build guide](README.md#run-the-app). Install Flutter 3.50.4, Python 3.12 or 3.13, uv and FFmpeg with ffprobe.
3. Launch **Try Magic Fold** to reproduce an editing flow with bundled media. A backend is optional. For server changes see [server/README.md](server/README.md).
4. Write a regression test for a bug or demonstrate the new behavior with a focused test. Run the checks below before opening a pull request.

```sh
dart format lib/example.dart  # replace with Dart files you changed
flutter test test/fold_editor_test.dart
sh tool/check.sh
```

The full check enforces the Flutter lockfile, runs static analysis and Flutter tests, then checks the service with Ruff and pytest. Install both `ffmpeg` and `ffprobe` to exercise the media tests. CI installs both.

## Review checklist

- Keep the editor usable offline. Explain any new network access, permissions or storage.
- Preserve old drafts. Keep preview and export consistent when changing rendering.
- For layout work, check a narrow phone, larger text, undo and a saved draft. For rendering, check both sides of a slide boundary.
- Update lockfiles intentionally. Include source and licensing details for new media, fonts or models.
- Use sample media in screenshots. Keep private drafts, signing material and local configuration out of Git.

Describe the user-visible outcome, test evidence and remaining limitations. Contributions are made under the [project license](LICENSE).

For a GitHub release, follow the [release checklist](docs/releasing.md).
