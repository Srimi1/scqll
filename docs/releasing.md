# Escape releases

Treat a release as a new tag pointing to one verified commit. Use the same version
in the app’s About dialog, Android installer name, source archive, changelog and
GitHub title. The About dialog reads the bundled pubspec, so changing the manifest
updates the in-app version and platform builds together.

## Before building

1. Check the current GitHub releases and remote tags. Record the previous stable
   tag and full commit, and choose a new, unused tag. Increase the build number in
   `pubspec.yaml`. Use a suffix such as `-beta.1` for a pilot.
2. Keep the release in a clean checkout of its exact commit. Run `sh tool/check.sh`
   and wait for GitHub's **Checks** workflow on that same commit. Use a new directory
   under `build/github/<tag>` for release outputs.
3. Build the Android ARM64 APK with the intended configuration. Pilot builds turn
   on AI Mode with `--dart-define=ESCAPE_AI_PILOT=true`. Align and sign the APK with
   the existing release signer. Test a fresh launch and an in-place upgrade from
   the previous release on an isolated device or emulator.

## Before publishing

Create the source archive from the release commit with `tool/source_archive.py`,
using `--prefix Escape-<version> --require-secret-scan`. Verify the signed APK
and source with `tool/release_identity.py --help` and attach the resulting
versioned identity JSON, notices and checksums.

Push the new annotated tag and use `gh release create --verify-tag` to publish
that exact tag. Use `--prerelease --latest=false` for pilots. Compare remote
asset digests to the local checksums and confirm the previous stable release
still points to its original commit and assets. Give any correction a new tag and
build number.

Live ChatGPT sign-in and approved image generation on physical iPhone and
Android are required before promoting AI Mode to a joint stable mobile release.
