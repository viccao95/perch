import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]

class DistributionTests(unittest.TestCase):
    def test_public_build_never_defaults_to_local_signing(self):
        for identity, profile, error in [
            ("", "", "Developer ID Application"),
            ("local", "test", "Developer ID Application"),
            ("0"*40, "", "notarytool"),
        ]:
            with self.subTest(identity=identity):
                result = subprocess.run(["bash", "package.sh", "--public"], cwd=ROOT, capture_output=True,
                    text=True, env=dict(os.environ, PERCH_DEVELOPER_ID=identity, PERCH_NOTARY_PROFILE=profile))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(error, result.stderr)
