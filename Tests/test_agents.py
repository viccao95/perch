import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
import uuid
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Sources"))
import agents


class BranchTests(unittest.TestCase):
    def test_only_requested_descendants_and_public_reply(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            (home / "sessions").mkdir()
            parent, first, other, nested, foreign = [str(uuid.uuid4()) for _ in range(5)]
            with sqlite3.connect(home / "state_5.sqlite") as db:
                db.executescript("""create table threads(id,cwd,agent_nickname,agent_role,agent_path,model,updated_at,archived,rollout_path,name,title,created_at);
                  create table thread_spawn_edges(parent_thread_id,child_thread_id,status);""")
                for n,identity in enumerate([parent, first, other, nested, foreign]):
                    path=home/"sessions"/(identity+".jsonl")
                    path.write_text(json.dumps({"type":"response_item","payload":{"type":"message","role":"assistant","phase":"final_answer","content":[{"type":"output_text","text":"Result "+identity}]}})+"\n")
                    db.execute("insert into threads values (?,?,?,?,?,?,?,?,?,?,?,?)",(identity,str(home) if identity!=foreign else "/",identity,"","","",1,0,str(path),"test","",n))
                for root,child in [(parent,first),(parent,other),(first,nested),(parent,foreign)]:
                    db.execute("insert into thread_spawn_edges values(?,?,?)",(root,child,"open"))
            agents.request={"workspace":str(home)}
            try:
                for remote in [False, True]:
                    rows=agents.scan(home,parent,remote,selected=[first],branches=[first])["agents"]
                    self.assertEqual([a["id"] for a in rows],[first,nested])
                    self.assertEqual(rows[0]["reply"],"Result "+first)
                    self.assertFalse(rows[1]["reply"])
                self.assertEqual(agents.scan(home,parent,True,branches=[foreign])["agents"],[])
            finally:
                del agents.request
