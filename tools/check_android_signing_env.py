#!/usr/bin/env python3
"""Fail closed when release signing secrets are incomplete or debug-named."""

import base64
import binascii
import os
import sys

REQUIRED = (
    "VELOCEAR_KEYSTORE_BASE64",
    "VELOCEAR_ANDROID_STORE_PASSWORD",
    "VELOCEAR_ANDROID_KEY_ALIAS",
    "VELOCEAR_ANDROID_KEY_PASSWORD",
)


def main() -> int:
    missing = [name for name in REQUIRED if not os.environ.get(name)]
    if missing:
        print("Required Android signing settings are missing: " + ", ".join(missing), file=sys.stderr)
        return 2
    if os.environ["VELOCEAR_ANDROID_KEY_ALIAS"].lower() == "androiddebugkey":
        print("The Android debug key alias cannot sign a release.", file=sys.stderr)
        return 2
    try:
        decoded = base64.b64decode(os.environ["VELOCEAR_KEYSTORE_BASE64"], validate=True)
    except (binascii.Error, ValueError):
        print("The Android release keystore setting is not valid base64.", file=sys.stderr)
        return 2
    if not decoded:
        print("The Android release keystore setting is empty.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
