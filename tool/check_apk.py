"""Verify the Flutter payload of a debug APK before device smoke testing."""

import sys
from pathlib import Path
from zipfile import ZipFile


def verify(path: Path) -> None:
    with ZipFile(path) as apk:
        names = set(apk.namelist())
        for name in (
            "kernel_blob.bin",
            "vm_snapshot_data",
            "isolate_snapshot_data",
            "AssetManifest.bin",
            "assets/u2netp.onnx",
        ):
            asset = f"assets/flutter_assets/{name}"
            # Flutter can legitimately emit an empty VM snapshot.
            if asset not in names or (
                name != "vm_snapshot_data" and not apk.getinfo(asset).file_size
            ):
                raise SystemExit(f"{path} missing required Flutter payload {asset}")
        if not any(name.endswith("/libflutter.so") for name in names):
            raise SystemExit(f"{path} missing Flutter engine")
        corrupt = apk.testzip()
        if corrupt:
            raise SystemExit(f"{path} corrupt entry {corrupt}")
    print(f"Verified debug Flutter payload in {path}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Usage: python3 tool/check_apk.py PATH_TO_DEBUG_APK ...")
    for argument in sys.argv[1:]:
        verify(Path(argument))
