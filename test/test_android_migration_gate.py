import pathlib
import subprocess
import sys
import unittest

SCRIPT = pathlib.Path(__file__).parents[1] / "tools" / "check_android_migration_gate.py"
BETA14 = "f4daa09fe4d129084fc1da996af0defba5450883d90389a23901130434f3bcd8"
NEW_CERT = "328f60b1d587f19c43bf5df30ae05acdc282f1e9c0f89890b7c5eb7f8483a02f"


class AndroidMigrationGateTest(unittest.TestCase):
    def run_gate(self, fingerprint, approved="false"):
        return subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--approved-fingerprint",
                fingerprint,
                "--migration-approved",
                approved,
            ],
            text=True,
            capture_output=True,
        )

    def test_beta14_signer_does_not_need_migration_approval(self):
        self.assertEqual(self.run_gate(BETA14).returncode, 0)

    def test_new_signer_is_blocked_until_migration_is_approved(self):
        self.assertNotEqual(self.run_gate(NEW_CERT).returncode, 0)
        self.assertEqual(self.run_gate(NEW_CERT, "true").returncode, 0)

    def test_rejects_invalid_fingerprint(self):
        self.assertNotEqual(self.run_gate("bad-fingerprint", "true").returncode, 0)


if __name__ == "__main__":
    unittest.main()
