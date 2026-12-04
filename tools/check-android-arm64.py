"""Verify that the ARM64 download is smaller and contains only ARM64 code."""

import pathlib
import sys
import zipfile


universal, arm64 = map(pathlib.Path, sys.argv[1:])
with zipfile.ZipFile(arm64) as package:
    libraries = {
        entry.split("/")[1]
        for entry in package.namelist()
        if entry.startswith("lib/") and entry.endswith(".so")
    }
    if libraries != {"arm64-v8a"}:
        sys.exit(f"Unexpected ARM64 APK architectures: {sorted(libraries)}")
    expanded = sum(entry.file_size for entry in package.infolist())

universal_size = universal.stat().st_size
arm64_size = arm64.stat().st_size
if arm64_size >= universal_size:
    sys.exit("ARM64 APK is not smaller than the universal APK.")
print(f"Universal APK: {universal_size:,} bytes")
print(f"ARM64 APK: {arm64_size:,} bytes, {expanded:,} bytes expanded")
