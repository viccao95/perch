import fcntl
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("relay", Path(__file__).resolve().parents[1] / "Sources/relay.py")
relay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(relay)


class ListenerTests(unittest.TestCase):
    def test_locked_only_while_running(self):
        event = {"tool_name": "Bash", "tool_input": {"command": "echo demo"}}
        with tempfile.TemporaryDirectory() as tmp, patch.object(relay, "BASE", tmp), \
                patch.dict(os.environ, SHELL="/bin/zsh"), patch.object(os, "kill", side_effect=PermissionError):
            flag = Path(tmp, "enabled")
            flag.write_text("123")
            lock = Path(tmp, "listener.lock")
            self.assertEqual(relay.hook(event), {})
            with lock.open("wb") as f:
                self.assertEqual(relay.hook(event), {})
                fcntl.flock(f, fcntl.LOCK_EX)
                with patch.object(relay.sys, "executable", "/Library/Developer/CommandLineTools/usr/bin/python3"):
                    command=relay.hook(event)["hookSpecificOutput"]["updatedInput"]["command"]
                    self.assertTrue(command.startswith(relay.sys.executable + " -I "))
                self.assertEqual(relay.hook(dict(event, tool_input={"command":"echo demo","tty":True})), {})
                flag.unlink()
                self.assertEqual(relay.hook(event), {})
                flag.write_text("123")
            self.assertEqual(relay.hook(event), {})
