import os
import pathlib
import subprocess
import sys
import unittest

SCRIPT = pathlib.Path(__file__).parents[1] / "tools" / "check_android_signing_env.py"
GOOD = {
    "VELOCEAR_KEYSTORE_BASE64": "bm90LWEtcmVhbC1rZXk=",
    "VELOCEAR_ANDROID_STORE_PASSWORD": "private",
    "VELOCEAR_ANDROID_KEY_ALIAS": "velocear-release",
    "VELOCEAR_ANDROID_KEY_PASSWORD": "private",
}


class AndroidSigningEnvironmentTest(unittest.TestCase):
    def run_check(self, overrides=None):
        env = os.environ.copy()
        for name in GOOD:
            env.pop(name, None)
        env.update(GOOD)
        env.update(overrides or {})
        return subprocess.run([sys.executable, str(SCRIPT)], env=env, capture_output=True, text=True)

    def test_requires_all_signing_credentials(self):
        self.assertNotEqual(self.run_check({"VELOCEAR_ANDROID_KEY_PASSWORD": ""}).returncode, 0)
        self.assertEqual(self.run_check().returncode, 0)

    def test_rejects_debug_key_alias(self):
        result = self.run_check({"VELOCEAR_ANDROID_KEY_ALIAS": "AndroidDebugKey"})
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("private", result.stderr)

    def test_rejects_malformed_keystore_encoding_without_printing_it(self):
        secret_like = "not-valid-private-material"
        result = self.run_check({"VELOCEAR_KEYSTORE_BASE64": secret_like})
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn(secret_like, result.stderr)


if __name__ == "__main__":
    unittest.main()
