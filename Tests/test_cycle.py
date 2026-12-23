import json, os, sqlite3, tempfile, unittest
from pathlib import Path
from Sources.cycle import summarize

class CycleTests(unittest.TestCase):
    def test_account_window_and_dedup(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            (home/'sessions').mkdir()
            def record(response,model,time='2026-12-01T00:00:00Z'):
                return json.dumps(dict(type='token_usage_record',timestamp=time,payload=dict(
                    response_id=response,model=model,usage=dict(input_tokens=10,output_tokens=5,
                    cached_input_tokens=7,reasoning_output_tokens=2,total_tokens=15))))+'\n'
            with sqlite3.connect(home/'state_5.sqlite') as db:
                db.execute('create table threads(creator_account_id,creator_user_id,rollout_path)')
                for i,(account,user) in enumerate([('a','u'),('b','u'),('a','v'),('a','u')]):
                    path=home/'sessions'/f'{i}.jsonl'
                    path.write_text(record('shared','model-A')+record(str(i),'model-B')+
                                    record('earlier','old','2026-11-30T23:59:59Z')+
                                    record('reset','new','2026-12-08T00:00:00Z'))
                    os.utime(path,(1796688000,1796688000))
                    db.execute('insert into threads values(?,?,?)',(account,user,str(path)))
            usage=summarize(home,'a','u',1796083200,1796688000)
            self.assertEqual(usage['models'],{'model-A':15,'model-B':30})
            self.assertEqual((usage['input'],usage['output']),(30,15))
            self.assertEqual(usage['cached'],21)
            with path.open('a') as f:
                f.write(record('missing','A').replace('"cached_input_tokens": 7','"cached_input_tokens": null'))
            os.utime(path,(1796688000,1796688000))
            self.assertIsNone(summarize(home,'a','u',1796083200,1796688000)['cached'])
