#!/usr/bin/env python3
"""Require explicit migration approval before publishing a new Android signer."""

import argparse
import re
import sys

BETA14_CERT = "f4daa09fe4d129084fc1da996af0defba5450883d90389a23901130434f3bcd8"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--approved-fingerprint", required=True)
    parser.add_argument("--migration-approved", default="false")
    args = parser.parse_args()

    fingerprint = args.approved_fingerprint.lower().replace(":", "")
    if not re.fullmatch(r"[0-9a-f]{64}", fingerprint):
        parser.error("approved fingerprint must be 64 hexadecimal characters")
    if fingerprint != BETA14_CERT and args.migration_approved.lower() != "true":
        print(
            "Publishing with a signer different from beta 14 requires explicit migration approval.",
            file=sys.stderr,
        )
        return 2
    print("Android signer migration gate passed for release publication.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
