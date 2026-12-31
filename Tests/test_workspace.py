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

    def test_invalid_root_keeps_nested_repositories(self):
        (self.root/".git").mkdir()
        paths = [self.root/name for name in ("alpha", "beta", "group/gamma")]
        for repo in paths:
            subprocess.run(["git", "init", "-q", str(repo)], check=True)
        (self.root/"group/.git").write_text("gitdir: missing")
        data = subprocess.check_output([sys.executable, "-I", "-B", SOURCES/"discover.py",
                                        token(self.root), "details", token(self.root)])
        self.assertEqual([r["path"] for r in json.loads(data)], list(map(str, paths)))
        self.assertFalse(list((self.root/".git").iterdir()))
        subprocess.run(["git", "init", "-q", str(self.root.parent)], check=True)
        nested = subprocess.check_output([sys.executable, "-I", "-B", SOURCES/"discover.py",
                                          token(self.root), "details", token(self.root.parent)])
        self.assertEqual(json.loads(nested), json.loads(data))

    def test_inspect_never_falls_back_to_parent(self):
        import runpy
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        nested = self.root/"invalid"
        (nested/".git").mkdir(parents=True)
        action = runpy.run_path(str(SOURCES/"actions.py"))["run"]
        with self.assertRaises(ValueError):
            action(dict(root=str(nested), op="inspect"), False)

    def test_nested_github(self):
        repo = self.root / "sources/Example"
        repo.mkdir(parents=True)
        subprocess.run(["git","init","-q",str(repo)],check=True)
        subprocess.run(["git","-C",str(repo),"remote","add","origin","git@github.com:example/demo.git"],check=True)
        (repo/"sample.txt").write_text("test")
        (self.root/"alias").symlink_to(repo,target_is_directory=True)
        for path in ("node_modules/ignored/.git","sources/deeper/ignored/.git"):
            (self.root/path).mkdir(parents=True)
        results = json.loads(subprocess.check_output([sys.executable,"-I","-B",SOURCES/"discover.py",
                              token(self.root),"details",token(self.root)]))
        self.assertEqual([r["path"] for r in results],[str(repo)])
        self.assertEqual(results[0]["web"],"https://github.com/example/demo")
        self.assertEqual(results[0]["changes"],["?? sample.txt"])
