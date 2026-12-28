# FlowFrame

A local-first carousel editor for iPhone and Android. FlowFrame uses a single horizontal canvas. Photos, lettering, artwork and clips can cross boundaries between up to 20 slides. No purchase, watermark, login or server is required to edit or export.

## Run the app

Use Flutter 3.50.4 with Dart 3.14.4, JDK 17 and an Android SDK, or Xcode on macOS. The targets are Android API 26+ and iOS 16+. Native dependencies and build artifacts occupy several gigabytes. The first build requires network access. Keep the lockfiles.

```sh
. ./tool/environment.sh
flutter pub get --enforce-lockfile
flutter devices
flutter run
flutter build apk --debug --target-platform android-arm64 --split-per-abi
python3 tool/check_apk.py build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk
flutter build ios --simulator --debug
```

Keep the project build directories local. Moving an existing Android build to a symlinked directory caused a debug APK to omit the Dart kernel during testing. The APK check verifies the Flutter payload before installation. The command above targets ARM64 phones.

For a personal iPhone, open `ios/Runner.xcworkspace`, set a unique bundle ID and select your Apple development team. Use your own signing setup for distribution. The debug APK is for testing only. The simulator app cannot be installed on a physical phone.

## Edit a carousel

1. Choose **New carousel**, **Panorama**, **Grid** or a template. Pick an aspect ratio and slide count. Template illustrations show example placement. Your media fills the slots.
2. Use **Media** for multiple files. Tap a slot to fill it or tap **Fill all**. Pinch and rotate a layer, drag its lower-right handle or double-tap a photo to crop. Pinch empty space to zoom the canvas. Tap the percentage to recenter.
3. Scroll the bottom toolbar for more tools. **Layers** selects, locks and groups objects. Long-press slide thumbnails to reorder. An object moves with the slide containing its center. Changing format preserves layer sizes and shifts the vertical center.
4. Use **Cutout** on a photo. Restore or erase sections of the mask, then apply. The original stays in the project. Use undo to return to it.
5. **Preview** and **Export** render real files. Swipe through the output, then save all or share. Select numbered files in order if a receiving app sorts them differently. JPEG and PNG support 1080 and 2160 pixel widths. Clips produce H.264 MP4 slides at 1080 px and 30 fps. Scrolling MP4 is silent and runs two seconds per slide.
6. Edits are saved locally. Back saves a cover. Long-press a recent project to delete its draft and copied media. Uninstalling the app removes local projects. Exported photos saved to the system gallery remain there.

## Architecture

- The Flutter shell uses Riverpod for the project library. Immutable project snapshots include layers in paint order and undo history is session-local. Drift stores each current document and its previous version in SQLite. Asset references are relative to app-managed project folders.
- The shared painter uses a 1080-unit slide width, renders intersecting originals and crops padded tiles to exact dimensions. Preview thumbnails use smaller decodes. Full exports process slides sequentially.
- FFmpegKit handles video trims, overlapping compositions, audio and MP4 output. The native Flutter video player handles playback. Rectangular video slots do not have photo-only masks or filters.
- The catalog contains 100 editable variations in 10 themes, 50 grid arrangements, 30 font families, 200 shape/color sticker variants, 30 frame variants, 40 gradients and 25 filter selections including original. Source artwork is procedural. These counts include variants.
- [Optional self-hosting](server/README.md) adds an account, curated layouts, server-side effects and Instagram scheduling. The app contacts a configured host only for online tools. Personal accounts and TikTok use the system share sheet.

## Testing and limits

Run `tool/check.sh` with Flutter and uv installed. Use `dart format lib test` and run the focused tests for each change. Submit tests with fixes. Keep fonts and artwork redistributable. Do not include media, credentials or build caches in changes.

The automated suite covers tile seams, twenty portrait slides, template round trips, reordering, draft recovery, editing controls, moderation, private assets and duplicate worker claims. Before shipping, test the native picker, EXIF and HEIC orientation, limited-library permissions, saves, large 4K inputs, clip timing, cutout quality, actual account callbacks and device performance. A very large decoded source or several simultaneous video layers may exceed device memory. Draft autosave does not include uncommitted in-progress gestures. Real-device frame rate and platform-specific gallery ordering are unguaranteed.

### Device checks

In an Android 12 ARM64 emulator, a five-slide text draft survived reopening. Saving the carousel produced five 1080 × 1350 JPEGs. FFprobe measured 300 H.264 frames at 30 fps in the 10-second scrolling MP4. Android uses conservative FFmpeg and x264 CPU settings to avoid an illegal SVE instruction encountered during testing. Encoding may take longer. One input timeout occurred while opening Export during a concurrent build. It did not repeat on a fresh launch. Verify responsiveness on physical phones before distribution.

The iPhone simulator smoke test covered launch. Signing, physical iPhones and live publishing were outside these checks.

## License

Original application and server code are licensed under [AGPL-3.0-only](LICENSE). Include the corresponding source and build instructions when distributing builds or hosting modified versions. See [third-party notices](NOTICE.md). This independent project does not include SCRL code, brand assets or template files.

## Source distribution

Run `python3 tool/source_archive.py` from the project root to generate a source-only zip under build. The script uses an allowlist to exclude credentials, derived artifacts and private media. The video integration test runs through the host FFmpeg and FFprobe when both are on PATH. Flutter targets use FFmpegKit instead. The optional environment script points to a local SDK under ~/.flowframe-sdk when available. It does not modify shell startup files.
