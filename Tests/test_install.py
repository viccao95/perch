import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class InstallTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home = Path(folder.name)
        self.app = self.home / "A folder" / "Perch.app"
        self.app.mkdir(parents=True)
        self.marker = self.app / "unrelated"
        self.marker.write_text("keep")

    def run_script(self, name, *args, timeout=10):
        result = subprocess.run(["bash", name+".sh", "--app", self.app, *args],
                                cwd=ROOT, env=dict(os.environ, HOME=str(self.home)),
                                input="", capture_output=True, text=True, timeout=timeout)
        self.assertEqual(self.marker.read_text(), "keep")
        self.assertNotEqual(result.returncode, 0)
        return result.stderr

    def test_never_replace_another_app(self):
        self.assertIn("not Perch", self.run_script("install"))

    def test_uninstall_rejects_other_app_even_when_confirmed(self):
        self.assertIn("not Perch", self.run_script("uninstall", "--yes"))

    def test_no_silent_enrollment(self):
        import plistlib
        contents = self.app / "Contents"
        contents.mkdir()
        (contents / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier":"app.perch.desktop"}))
        self.assertIn("signing-id", self.run_script("install"))
        self.assertFalse((self.home / "Library/Application Support/Perch/signing-id").exists())

    def test_symlink_is_not_followed(self):
        real = self.app
        self.app = self.home / "Perch.app"
        self.app.symlink_to(real)
        for mode in ("install", "uninstall"):
            self.assertIn("non-symlink", self.run_script(mode))

    def test_missing_target_does_not_create_a_key_without_consent(self):
        self.app = self.home / "Perch.app"
        # A clean runner must type-check SwiftUI before the consent prompt.
        self.assertIn("Cancelled", self.run_script("install", timeout=180))
        self.assertFalse(self.app.exists())
        self.assertFalse((self.home / "Library/Application Support/Perch/signing-id").exists())

    def test_initializer_requires_consent_even_when_invoked_directly(self):
        result = subprocess.run(["bash", "Scripts/init-signing.sh", str(self.home/"absent")],
                                cwd=ROOT, env=dict(os.environ, HOME=str(self.home)),
                                input="n\n", capture_output=True, text=True)
        self.assertIn("Cancelled", result.stderr)
        self.assertIn(str(self.home/"absent"), result.stdout)
