import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path


class EditorTests(unittest.TestCase):
    def test_editor_shows_staged_and_saved_worktree(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            subprocess.run(["git","init","-q",str(root)], check=True)
            file = root/"示例 file.txt"
            file.write_text("first\n")
            subprocess.run(["git","-C",str(root),"add",file.name],check=True)
            file.write_text("second\n")
            request = dict(workspace=str(root),root=str(root),path=file.name,op="editorDiff")
            for remote in (False, True):
                run = runpy.run_path(str(Path(__file__).resolve().parents[1]/"Sources/actions.py"),
                                     dict(remoteMode=remote,request=request))["run"]
                diff=run(request,remote)["message"]
                self.assertIn("+first",diff)
                self.assertIn("+second",diff)
                self.assertEqual(file.read_text(),"second\n")

    def test_nested_untracked_and_outside_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            workspace=Path(tmp).resolve()
            root=workspace/"nested"
            subprocess.run(["git","init","-q",str(root)],check=True)
            (root/"new.txt").write_text("untracked content")
            action=runpy.run_path(str(Path(__file__).resolve().parents[1]/"Sources/actions.py"))["run"]
            req=dict(root=str(workspace),op="editorDiff",path="nested/new.txt")
            self.assertIn("+untracked content",action(req,False)["message"])
            for name in ("../escape", "nested/.git/config", "/etc/passwd"):
                with self.assertRaises(ValueError):
                    action(dict(req,path=name),False)
