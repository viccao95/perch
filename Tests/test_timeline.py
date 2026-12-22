import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
import importlib.util
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("bridge", Path(__file__).resolve().parents[1]/"Sources/bridge.py")
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)


class TimelineTests(unittest.TestCase):
    def test_remote_progress_at_command_start(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp).resolve()
            (home/"data").mkdir()
            (home/".codex").symlink_to(home/"data",target_is_directory=True)
            log = home / ".codex/sessions/demo.jsonl"
            log.parent.mkdir(parents=True)
            with sqlite3.connect(home / ".codex/state_5.sqlite") as db:
                db.execute("CREATE TABLE threads(id,archived,rollout_path,cwd)")
                db.execute("INSERT INTO threads VALUES ('demo',0,?,?)",(str(log),str(home)))
            events = []
            for i, phase in enumerate(["commentary","final_answer","commentary"]):
                item = dict(type="AgentMessage",phase=phase,id=str(i),content=[dict(text="Step "+str(i))])
                events.append(json.dumps(dict(timestamp=f"1970-01-01T00:00:0{i}Z", type="event_msg",
                    payload=dict(type="item_completed",turn_id="turn",item=item))))
            log.write_text("\n".join(events)+"\n")
            with patch.object(bridge,"HOME",home),patch.object(bridge,"ROOT",home):
                self.assertEqual(bridge.context_at("demo",1.5),dict(turn="turn",step="0",label="Step 0"))
                self.assertEqual(bridge.context_at("demo",2.5)["step"],"2")
                self.assertEqual(bridge.context_at("missing",2.5),{})
                outside=home/"outside.jsonl"
                log.rename(outside)
                log.symlink_to(outside)
                self.assertEqual(bridge.context_at("demo",2.5),{})
                log.unlink()
                outside.rename(log)
                with patch.object(bridge,"ROOT",home/"other"):
                    self.assertEqual(bridge.context_at("demo",2.5),{})
