#!/usr/bin/env python3
"""Require APKs to use the pinned, non-debug Android release identity."""

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

FINGERPRINT = re.compile(r"Signer #[0-9]+ certificate SHA-256 digest: ([0-9a-fA-F]{64})")


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apksigner", required=True)
    parser.add_argument("--approved-fingerprint", required=True)
    parser.add_argument("--commit-sha", default="")
    parser.add_argument("--report-json")
    parser.add_argument("--checksums-dir")
    parser.add_argument("universal_apk")
    parser.add_argument("arm64_apk")
    args = parser.parse_args()
    expected = args.approved_fingerprint.lower().replace(":", "")
    if not re.fullmatch(r"[0-9a-f]{64}", expected):
        parser.error("approved fingerprint must be 64 hexadecimal characters")
    if bool(args.report_json) != bool(args.checksums_dir) or (args.report_json and not args.commit_sha):
        parser.error("--report-json and --checksums-dir must be used together with --commit-sha")

    artifacts = []
    signers = []
    labeled_apks = (("universal", Path(args.universal_apk)), ("arm64", Path(args.arm64_apk)))
    for variant, apk in labeled_apks:
        if not apk.is_file():
            print(f"APK file is missing: {apk.name}", file=sys.stderr)
            return 2
        result = subprocess.run(
            [args.apksigner, "verify", "--print-certs", apk],
            text=True,
            capture_output=True,
            check=False,
        )
        if result.returncode:
            print(f"APK signature verification failed: {apk.name}", file=sys.stderr)
            return 2
        output = result.stdout + result.stderr
        if re.search(r"CN=Android Debug", output, re.IGNORECASE):
            print(f"Debug signing certificate rejected: {apk.name}", file=sys.stderr)
            return 2
        apk_signers = FINGERPRINT.findall(output)
        if len(apk_signers) != 1 or apk_signers[0].lower() != expected:
            print(f"APK must have exactly one signer matching the pinned identity: {apk.name}", file=sys.stderr)
            return 2
        signer = apk_signers[0].lower()
        artifacts.append(
            {
                "filename": apk.name,
                "variant": variant,
                "size_bytes": apk.stat().st_size,
                "sha256": sha256_file(apk),
                "signing_certificate_sha256": signer,
                "verification_result": "passed",
            }
        )
        signers.append(signer)
    if len(set(signers)) != 1:
        print("All APK variants must use the same release certificate.", file=sys.stderr)
        return 2

    if args.report_json:
        report_path = Path(args.report_json)
        checksums_dir = Path(args.checksums_dir)
        report_path.parent.mkdir(parents=True, exist_ok=True)
        checksums_dir.mkdir(parents=True, exist_ok=True)
        report = {
            "build_commit_sha": args.commit_sha,
            "signing_certificate_sha256": expected,
            "all_artifacts_share_signing_certificate": True,
            "verification_result": "passed",
            "artifacts": artifacts,
        }
        report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        for artifact in artifacts:
            checksum = checksums_dir / f"SHA256SUMS-{artifact['variant']}.txt"
            checksum.write_text(
                f"{artifact['sha256']}  {artifact['filename']}\n",
                encoding="utf-8",
            )

    print(f"Verified both APK variants against the pinned release identity {expected}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
