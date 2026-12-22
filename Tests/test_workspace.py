import base64
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SOURCES = Path(__file__).resolve().parents[1] / "Sources"


def token(path):
    return base64.b64encode(str(path).encode()).decode()


class WorkspaceTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve() / "demo's 工作区"
        self.root.mkdir()
        self.file = self.root / "test.txt"
        self.file.write_text("example")

    def bridge(self, path, op="read", root=None, **kw):
        script = token((SOURCES / "bridge.py").read_text())
        result = subprocess.run([sys.executable, "-I", "-B", "-c",
            f'import base64;exec(base64.b64decode("{script}"))', token(root or self.root), "files"],
            input=json.dumps(dict(path=path, op=op, **kw)), capture_output=True, text=True)
        return json.loads(result.stdout)

    def test_edit_and_stale_revision(self):
        rev = self.bridge("test.txt")["rev"]
        self.assertIn("rev", self.bridge("test.txt", "save", text="updated", rev=rev))
        self.assertIn("error", self.bridge("test.txt", "save", text="old", rev=rev))
        self.assertEqual(self.file.read_text(), "updated")

    def test_boundaries(self):
        (self.root / "alias").symlink_to(self.root.parent)
        for name in ("../", "alias", "/etc", ".git"):
            self.assertIn("error", self.bridge(name, "list"))
        self.assertIn("error", self.bridge(".", "list", root="/"))

    def test_git_from_subdirectory(self):
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        nested = self.root / "nested"
        nested.mkdir()
        data = subprocess.check_output([sys.executable, "-I", "-B", SOURCES / "discover.py",
                                        token(nested), "details", token(self.root)])
        self.assertEqual(json.loads(data)[0]["path"], str(self.root))
