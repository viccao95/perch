import io
import runpy
import tempfile
import unittest
from pathlib import Path


class UploadTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.dest = self.root/"remote target"
        self.dest.mkdir()
        self.folder = self.root/"文件夹 '1'"
        self.folder.mkdir()
        (self.folder/"子目录").mkdir()
        (self.folder/"子目录"/"data.bin").write_bytes(bytes(range(256))*8192)
        self.file = self.root/"--test.txt"
        self.file.write_text("demo")
        self.module = runpy.run_path(str(Path(__file__).resolve().parents[1]/"Sources/upload.py"))

    def payload(self):
        stream = io.BytesIO()
        self.module["send"](stream, self.dest, [self.folder,self.file])
        return stream.getvalue()

    def test_upload(self):
        (self.folder/".git").mkdir()
        (self.folder/".env").write_text("private")
        self.module["receive"](io.BytesIO(self.payload()))
        target = self.dest/self.folder.name
        self.assertEqual(list(target.iterdir()),[target/"子目录"])
        self.assertEqual((target/"子目录/data.bin").read_bytes(),bytes(range(256))*8192)
        self.assertEqual((self.dest/self.file.name).read_text(),"demo")

    def test_collision_preserves_every_item(self):
        existing=self.dest/self.file.name
        existing.write_text("keep")
        with self.assertRaises(FileExistsError):
            self.module["receive"](io.BytesIO(self.payload()))
        self.assertEqual(existing.read_text(),"keep")
        self.assertEqual(list(self.dest.iterdir()),[existing])

    def test_disconnect_and_traversal_leave_no_visible_files(self):
        for bad in [self.payload()[:-5],self.payload().replace(b"data.bin",b"../../../outside")]:
            with self.assertRaises(ValueError):
                self.module["receive"](io.BytesIO(bad))
            self.assertEqual(list(self.dest.iterdir()),[])
            self.assertFalse((self.root/"outside").exists())

    def test_reject_links_and_git_target(self):
        link=self.folder/"alias"
        link.symlink_to(self.file)
        with self.assertRaises(OSError):
            self.payload()
        link.unlink()
        self.dest=self.dest/".git"
        self.dest.mkdir()
        with self.assertRaises(ValueError):
            self.module["receive"](io.BytesIO(self.payload()))

    def test_no_visible_items_is_not_success(self):
        (self.folder/".env").write_text("private")
        with self.assertRaises(ValueError):
            self.module["send"](io.BytesIO(),self.dest,[self.folder/".env"])

    def test_duplicate_basenames_rejected_before_transfer(self):
        same=self.folder/self.file.name
        same.write_text("another")
        with self.assertRaises(FileExistsError):
            self.module["send"](io.BytesIO(),self.dest,[self.file,same])
