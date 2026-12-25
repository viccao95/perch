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
    def test_catch_up_before_publishing_old_live_state(self):
        with tempfile.TemporaryDirectory() as tmp:
            home=Path(tmp).resolve()
            log=home/'.codex/sessions/demo.jsonl'
            log.parent.mkdir(parents=True)
            with sqlite3.connect(home/'.codex/state_5.sqlite') as db:
                db.execute('CREATE TABLE threads(id,archived,rollout_path,cwd)')
                db.execute("INSERT INTO threads VALUES ('demo',0,?,?)",(str(log),str(home)))
            with patch.object(bridge,'HOME',home),patch.object(bridge,'ROOT',home):
                tail=bridge.ActivityTail('demo')
                row=dict(type='event_msg',payload=dict(type='item_completed',turn_id='demo',
                         item=dict(type='CommandExecution',command=['echo'],aggregated_output='x'*12000)))
                log.write_text((json.dumps(row)+'\n')*32+'{"type":"event_msg","payload":{"type":"task_complete"}}\n')
                self.assertTrue(tail.poll())
                self.assertTrue(tail.more)
                self.assertTrue(tail.poll())
                self.assertFalse(tail.more)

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

    def test_activity_tail_whitelist_and_cursor(self):
        import base64
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp).resolve()
            log = home/".codex/sessions/example.jsonl"
            log.parent.mkdir(parents=True)
            with sqlite3.connect(home/".codex/state_5.sqlite") as db:
                db.execute("CREATE TABLE threads(id,archived,rollout_path,cwd)")
                db.execute("INSERT INTO threads VALUES ('demo',0,?,?)",(str(log),str(home)))
            def event(kind, **data):
                return json.dumps(dict(type="event_msg", payload=dict(type="item_completed",
                          turn_id="turn",item=dict(type=kind,**data))))+"\n"
            log.write_text(event("Reasoning",text="PRIVATE")+event("AgentMessage",phase="final_answer",content=[dict(text="PRIVATE")])+
                           event("McpToolCall",id="job",tool="github.fetch_workflow_run_jobs",arguments={"run_id":7},
                                 result={"structuredContent":{"status":"queued"}},encrypted_content="PRIVATE"))
            with patch.object(bridge,"HOME",home),patch.object(bridge,"ROOT",home):
                tail=bridge.ActivityTail("demo")
                chunk=base64.b64decode(tail.poll())
                self.assertNotIn(b"PRIVATE",chunk)
                self.assertEqual(json.loads(chunk)["payload"]["item"]["arguments"]["run_id"],7)
                self.assertIsNone(tail.poll())
                with log.open("a") as f:f.write(event("CommandExecution",id="next",command=["echo","ok"]).rstrip())
                self.assertIsNone(tail.poll())
                with log.open("a") as f:f.write("\n")
                self.assertEqual(json.loads(base64.b64decode(tail.poll()))["payload"]["item"]["id"],"next")
                with log.open("a") as f:
                    for payload in [dict(type="reasoning",text="PRIVATE"),
                                    dict(type="function_call_output",call_id="unknown",output="PRIVATE"),
                                    dict(type="custom_tool_call",call_id="a",name="exec",input="test",encrypted_content="PRIVATE"),
                                    dict(type="custom_tool_call_output",call_id="a",output="returned")]:
                        print(json.dumps(dict(type="response_item",payload=payload)),file=f)
                data=base64.b64decode(tail.poll())
                self.assertNotIn(b"PRIVATE",data)
                self.assertEqual([json.loads(r)["payload"]["call_id"] for r in data.splitlines()],["a","a"])
                with patch.object(bridge,"ROOT",home/"other"):
                    self.assertIsNone(bridge.ActivityTail("demo").poll())
                outside=home/"outside.jsonl"
                log.rename(outside)
                log.symlink_to(outside)
                self.assertIsNone(bridge.ActivityTail("demo").poll())
