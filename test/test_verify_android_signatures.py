import pathlib
import json
import subprocess
import sys
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).parents[1] / "tools" / "verify_android_signatures.py"
BETA14 = "f4daa09fe4d129084fc1da996af0defba5450883d90389a23901130434f3bcd8"
NEW_CERT = "a" * 64


class AndroidSignatureVerificationTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.tmp.name)
        self.apk1 = root / "universal.apk"
        self.apk2 = root / "arm64.apk"
        self.apk1.touch()
        self.apk2.touch()
        self.signer = root / "apksigner"
        self.write_signer(NEW_CERT)

    def tearDown(self):
        self.tmp.cleanup()

    def write_signer(
        self, fingerprint, subject="CN=Velocear Release", code=0, arm64=None
    ):
        self.signer.write_text(
            "#!/bin/bash\n"
            "apk=\"${@: -1}\"\n"
            f"if [[ \"$apk\" == *arm64* ]]; then fingerprint={arm64 or fingerprint}; else fingerprint={fingerprint}; fi\n"
            f"echo 'Signer #1 certificate DN: {subject}'\n"
            "echo \"Signer #1 certificate SHA-256 digest: $fingerprint\"\n"
            f"exit {code}\n"
        )
        self.signer.chmod(0o755)

    def run_gate(self, approved, *extra):
        return subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--apksigner",
                str(self.signer),
                "--approved-fingerprint",
                approved,
                str(self.apk1),
                str(self.apk2),
                *extra,
            ],
            text=True,
            capture_output=True,
        )

    def test_signature_verification_does_not_approve_migration(self):
        # This verifier only validates APK identity. Release publication is gated separately.
        self.assertEqual(self.run_gate(NEW_CERT).returncode, 0)

    def test_accepts_one_expected_signer_per_apk(self):
        self.write_signer(BETA14)
        self.assertEqual(self.run_gate(BETA14).returncode, 0)

    def test_rejects_mismatched_variant_certificate(self):
        self.write_signer(NEW_CERT, arm64="b" * 64)
        self.assertNotEqual(self.run_gate(NEW_CERT, "true").returncode, 0)

    def test_rejects_debug_certificate_and_bad_signature(self):
        self.write_signer(NEW_CERT, "CN=Android Debug")
        self.assertNotEqual(self.run_gate(NEW_CERT, "true").returncode, 0)
        self.write_signer(NEW_CERT, code=1)
        self.assertNotEqual(self.run_gate(NEW_CERT, "true").returncode, 0)

    def test_rejects_invalid_fingerprint(self):
        self.assertNotEqual(self.run_gate("not-a-fingerprint").returncode, 0)

    def test_writes_non_sensitive_report_and_checksums(self):
        self.apk1.write_bytes(b"universal package")
        self.apk2.write_bytes(b"arm64 package")
        root = pathlib.Path(self.tmp.name)
        report = root / "verification.json"
        checksums = root / "checksums"
        result = self.run_gate(
            NEW_CERT,
            "--commit-sha",
            "abc123",
            "--report-json",
            str(report),
            "--checksums-dir",
            str(checksums),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        contents = json.loads(report.read_text())
        self.assertEqual(contents["build_commit_sha"], "abc123")
        self.assertEqual(contents["signing_certificate_sha256"], NEW_CERT)
        self.assertTrue(contents["all_artifacts_share_signing_certificate"])
        self.assertEqual([item["variant"] for item in contents["artifacts"]], ["universal", "arm64"])
        self.assertTrue(all(item["verification_result"] == "passed" for item in contents["artifacts"]))
        universal_checksum = (checksums / "SHA256SUMS-universal.txt").read_text()
        arm64_checksum = (checksums / "SHA256SUMS-arm64.txt").read_text()
        self.assertIn("universal.apk", universal_checksum)
        self.assertNotIn("arm64.apk", universal_checksum)
        self.assertIn("arm64.apk", arm64_checksum)
        self.assertNotIn("universal.apk", arm64_checksum)


if __name__ == "__main__":
    unittest.main()
