import unittest
from Sources.tokens import Ledger, counter

class Tokens(unittest.TestCase):
    def test_prefix_is_independent_and_does_not_count_the_previous_reply(self):
        for official in (0, 1100):
            l=Ledger(len)
            l.add('turn_context',dict(turn_id='one',model='gpt-6.3-astra'))
            l.add('response_item',message('user','a'*1101))
            l.add('response_item',message('assistant','reply'),100)
            for _ in range(2):
                self.assertEqual(l.report()['perch']['cached'],0)
            l.add('token_usage_record',dict(turn_id='one',model='gpt-6.3-astra',response_id='first',
                  turn_token_usage=dict(usage(1101),cached_input_tokens=official)))
            l.add('turn_context',dict(turn_id='two',model='gpt-6.3-astra'))
            l.add('response_item',message('user','new'))
            l.add('response_item',message('assistant','ok'),120)
            report=l.report()
            self.assertEqual(report['turns'][1]['perch'],dict(input=1109,output=2,cached=1101))
            self.assertEqual(report['perch'],dict(input=2210,output=7,cached=1101))
            self.assertEqual(report['turns'][0]['codex']['cached'],official)

    def test_tool_round_trip_reuses_only_previous_prompt(self):
        l=Ledger(len)
        l.add('turn_context',dict(turn_id='tools',model='gpt-6.3-astra'))
        l.add('response_item',message('user','x'*2049),1)
        l.add('response_item',dict(type='function_call',name='read',arguments='{}'),2)
        l.add('response_item',dict(type='function_call_output',output='file'),3)
        l.add('response_item',message('assistant','ok'),4)
        self.assertEqual(l.report()['perch'],dict(input=4108,output=8,cached=2049))
        self.assertIsNone(l.report()['codex'])

    def test_cache_window_by_model(self):
        for model,window in [('gpt-4o',300),('gpt-5.5',1800),('gpt-5.6',43200),('gpt-6.3-astra',43200)]:
            with self.subTest(model=model):
                l=Ledger(len)
                for t,expected in [(0,0),(window-1,2048),(2*window-1,0)]:
                    l.add('turn_context',dict(turn_id=str(t),model=model))
                    l.add('response_item',message('user','x'*2048))
                    l.add('response_item',message('assistant','ok'),t)
                    self.assertEqual(l.report()['turns'][-1]['perch']['cached'],expected)

    def test_cache_evidence(self):
        l=Ledger(len)
        for i,t in enumerate([1,60001,60005]):
            if i<2:
                l.add('turn_context',dict(turn_id=str(i),model='gpt-6'))
            l.add('response_item',message('user','x'*1200))
            l.add('response_item',message('assistant','ok'),t)
            row=l.report()['turns'][-1]
            self.assertEqual(row['cacheReason'],'expired' if i else 'first')
            self.assertEqual(row.get('gapSeconds'),60000 if i else None)
        l.add('compacted',dict(message='brief'))
        l.add('turn_context',dict(turn_id='third',model='gpt-6'))
        l.add('response_item',message('assistant','ok'),70000)
        self.assertEqual(l.report()['turns'][-1]['cacheReason'],'compact')

    def test_reset_prefix(self):
        l=Ledger(len)
        def run(t,model='gpt-6.3-astra',n=1200):
            l.add('turn_context',dict(turn_id=str(t),model=model))
            l.add('response_item',message('user','x'*n))
            l.add('response_item',message('assistant','y'),t)
            return l.report()['turns'][-1]['perch'].get('cached')
        self.assertEqual(run(1,n=1023),0)
        self.assertEqual(run(2),0)
        self.assertEqual(run(3),2224)
        self.assertEqual(run(2000),3425)
        self.assertEqual(run(2001,'gpt-4o'),0)
        self.assertEqual(run(2002,'gpt-4o'),5760)
        l.add('compacted',dict(replacement_history=[message('user','z'*6000)]))
        self.assertEqual(run(2003,'gpt-4o'),0)
        self.assertIsNone(run(None))
        self.assertIsNone(l.report()['perch'].get('cached'))

    @classmethod
    def setUpClass(cls):
        cls.count = staticmethod(counter(open_vocab()))

    def test_independent(self):
        ledger = Ledger(self.count)
        ledger.add('event_msg',dict(type='task_started',turn_id='a'))
        ledger.add('response_item',message('user','hello world'))
        ledger.add('response_item',message('assistant','hi'))
        for n in (9,9,12):
            ledger.add('token_usage_record',dict(turn_id='a',turn_token_usage=usage(n),thread_token_usage=usage(n)))
            row=ledger.report()['turns'][0]
            self.assertEqual(row['codex']['input'],n)
            self.assertEqual(row['perch'],dict(input=2,output=1))

    def test_cache_is_part_of_input(self):
        l=Ledger(self.count)
        u=dict(usage(100),cached_input_tokens=75)
        item=dict(turn_id='a',response_id='r',model='gpt-4o',usage=u,turn_token_usage=u,thread_token_usage=u)
        for _ in range(2):
            l.add('token_usage_record',item)
        row=l.report()['turns'][0]
        self.assertEqual(row['codex'],dict(input=100,output=1,cached=75))
        self.assertEqual(row['models']['gpt-4o'],101)
        self.assertEqual(l.report()['codex'],row['codex'])
        self.assertIsNone(row['perch'])

    def test_cache_deltas_and_unknown(self):
        l=Ledger(self.count)
        for key,n,c in [('x',10,8),('y',16,8),('z',19,None),('w',21,18),('v',23,99)]:
            u=dict(usage(n),cached_input_tokens=c)
            for _ in range(2):
                l.add('event_msg',dict(type='token_count',turn_id=key,info=dict(total_token_usage=u)))
        self.assertEqual([r['codex'].get('cached') for r in l.report()['turns']],[8,0,None,None,None])

    def test_switch_keeps_context_in_both_vocabularies(self):
        from pathlib import Path
        from Sources.tokens import encoding
        self.assertEqual(encoding('gpt-4o'),('o200k',False))
        self.assertEqual(encoding('gpt-4-0613'),('cl100k',False))
        self.assertEqual(encoding('gpt-6.3-astra'),('o200k',True))
        counts={'o200k':self.count,'cl100k':counter(Path('Assets/cl100k.gz').read_bytes(),'cl100k')}
        l=Ledger(counts)
        for model,response in [('gpt-4','1'),('gpt-4o','2')]:
            l.add('turn_context',dict(turn_id='a',model='unknown'))
            l.add('response_item',message('user','お誕生日おめでとう'))
            l.add('response_item',message('assistant','hi'))
            l.add('token_usage_record',dict(turn_id='a',response_id=response,model=model,usage=usage(999)))
        row=l.report()['turns'][0]
        self.assertEqual(row['perch'],dict(input=9+8+1+8,output=2))
        self.assertEqual(sorted(row['encodings']),['cl100k','o200k'])
        self.assertEqual(row["perchModels"],{"gpt-4":10,"gpt-4o":18})
        self.assertFalse(row.get('fallback',False))

    def test_fixed_mode_and_pending(self):
        from pathlib import Path
        counts={'o200k':self.count,'cl100k':counter(Path('Assets/cl100k.gz').read_bytes(),'cl100k')}
        for mode,n in [('auto',8),('o200k',8),('cl100k',9)]:
            l=Ledger(counts,mode)
            l.add('turn_context',dict(turn_id='x',model='gpt-4o'))
            l.add('response_item',message('user','お誕生日おめでとう'))
            l.add('response_item',message('assistant','hi'))
            for _ in range(2):
                self.assertEqual(l.report()['perch']['input'],n)
            l.add('token_usage_record',dict(turn_id='x',model='gpt-4o',turn_token_usage=usage(111)))
            self.assertEqual(l.report()['perch'],dict(input=n,output=1))

    def test_mixed_models(self):
        l=Ledger(self.count)
        for name, key in [('alpha','r1'),('beta','r2'),('alpha','r1')]:
            l.add('token_usage_record',dict(turn_id='a',model=name,response_id=key,usage=usage(5),turn_token_usage=usage(11)))
        self.assertEqual(l.report()['turns'][0]['models'],{'alpha':6,'beta':6})
        self.assertIsNone(l.report()['perch'])

    def test_image_payload_is_skipped_before_decoding(self):
        import json
        from Sources.tokens import token_record
        image = 'data:image/png;base64,' + 'A'*300000
        text = '文本 ' + json.dumps({'image_url':image[:50]})
        record = dict(type='compacted',payload=dict(replacement_history=[
            dict(type='message',content=[dict(text=text),dict(type="input_image",image_url=image)])]))
        decoded = token_record(json.dumps(record,ensure_ascii=False).encode())
        content = decoded['payload']['replacement_history'][0]['content']
        self.assertEqual(content[0]['text'],text)
        self.assertFalse(content[1]['image_url'])

    def test_repeated_context_and_compaction(self):
        l=Ledger(self.count)
        l.add('event_msg',dict(type='task_started',turn_id='a'))
        for p in [message('user','hello'),dict(type='function_call',name='read',arguments='{}'),
                  dict(type='function_call_output',output='hello world'),message('assistant','yes')]:
            l.add('response_item',p)
        self.assertEqual(l.report()['perch'],dict(input=6,output=3))
        l.add('compacted',dict(replacement_history=[message('developer','short')]))
        l.add('event_msg',dict(type='task_started',turn_id='b'))
        l.add('response_item',message('user','问题'))
        l.add('response_item',message('assistant','ok'))
        self.assertEqual(l.report()['turns'][1]['perch'],dict(input=2,output=1))
        self.assertIsNone(l.report()['codex'])

    def test_legacy_replay(self):
        l=Ledger(self.count)
        for key,n in [('a',12),('a',12),('b',18)]:
            l.add('event_msg',dict(type='task_started',turn_id=key))
            l.add('event_msg',dict(type='token_count',info=dict(total_token_usage=usage(n))))
        self.assertEqual(l.report()['turns'][1]['codex'],dict(input=6,output=0))
        self.assertEqual(l.report()['codex'],dict(input=18,output=1))
        self.assertIsNone(l.report()['perch'])

def message(role,text):
    return dict(type='message',role=role,content=[dict(type='input_text',text=text)])

def usage(n):
    return dict(input_tokens=n,output_tokens=1,total_tokens=n+1)

def open_vocab():
    from pathlib import Path
    return Path('Assets/o200k.gz').read_bytes()

class ReaderTests(unittest.TestCase):
    def test_incremental_wire(self):
        import base64, json, os, select, sqlite3, subprocess, sys, tempfile
        from pathlib import Path
        from Sources.tokens import transcript
        with tempfile.TemporaryDirectory() as tmp:
            home=Path(tmp)/'.codex'
            (home/'sessions').mkdir(parents=True)
            path=home/'sessions/test.jsonl'
            def line(kind,**p):
                return json.dumps(dict(type=kind,payload=p))+'\n'
            text=line('event_msg',type='item_completed',turn_id='sample',item=dict(type='UserMessage'))
            text+=line('response_item',**message('user','PRIVATE'))
            text+=line('response_item',**message('assistant','OK'))
            path.write_text(text)
            with sqlite3.connect(home/'state_5.sqlite') as db:
                db.execute('CREATE TABLE threads(id,cwd,rollout_path,archived)')
                db.execute("INSERT INTO threads VALUES ('sample',?,?,0)",(str(home),str(path)))
            self.assertEqual(transcript(home,'sample',tmp),transcript(home,str(path),''))
            with self.assertRaises(ValueError):
                transcript(home,'sample',tmp+'/other')
            blob=open_vocab()
            split=len(blob)
            blob+=Path('Assets/cl100k.gz').read_bytes()
            for spec in [[str(path),''],['sample',tmp]]:
                path.write_text(text)
                data=base64.b64encode(json.dumps(spec+[split,'auto']).encode()).decode()
                def reconnect(saved=b''):
                    params=base64.b64encode(json.dumps(spec+[split,'auto',len(saved)]).encode()).decode()
                    wire=subprocess.check_output([sys.executable,'-I','-B','Sources/tokens.py',params,str(len(blob)),'once'],
                                                 input=blob+saved,env=dict(os.environ,HOME=tmp),timeout=6)
                    self.assertNotIn(b'PRIVATE',wire)
                    state,report=wire.splitlines()
                    self.assertTrue(state.startswith(b'@'))
                    return state[1:],json.loads(report)
                state,original=reconnect()
                self.assertEqual(reconnect(state)[1],original)
                cmd=[sys.executable,'-I','-B','Sources/tokens.py',data,str(len(blob))]
                with subprocess.Popen(cmd,env=dict(os.environ,HOME=tmp),stdin=subprocess.PIPE,stdout=subprocess.PIPE) as proc:
                    def read():
                        self.assertTrue(select.select([proc.stdout],[],[],5)[0])
                        output=proc.stdout.readline()
                        self.assertNotIn(b'PRIVATE',output)
                        return json.loads(output)
                    try:
                        proc.stdin.write(blob)
                        proc.stdin.flush()
                        first=read()['turns'][0]
                        self.assertEqual(first['perch'],dict(input=1,output=1))
                        self.assertTrue(first['fallback'])
                        with path.open('a') as f:
                            f.write(line('event_msg',type='token_count',info=dict(total_token_usage=usage(7))))
                        self.assertEqual(read()['codex'],dict(input=7,output=1))
                        path.write_text(line('event_msg',type='task_started',turn_id='b'))
                        self.assertIsNone(read()['perch'])
                    finally:
                        proc.stdin.close()
                        proc.wait(timeout=5)

    def test_reattach_counts_only_complete_new_records(self):
        import contextlib,io,json,tempfile
        from pathlib import Path
        from Sources.tokens import watch
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'chat.jsonl'
            def line(kind,p):
                return json.dumps(dict(type=kind,payload=p))+'\n'
            def run(saved=None,mode='auto'):
                seen=[]
                stream=io.StringIO()
                with contextlib.redirect_stdout(stream):
                    watch(path,lambda text:seen.append(text) or len(text),True,mode,saved)
                self.assertNotIn('PRIVATE',stream.getvalue())
                checkpoint,output=stream.getvalue().splitlines()
                self.assertTrue(checkpoint.startswith('@'))
                return json.loads(checkpoint[1:]),json.loads(output),seen
            base=line('turn_context',dict(turn_id='one',model='gpt-5.6'))
            base+=line('response_item',message('user','PRIVATE'))
            base+=line('response_item',message('assistant','old'))
            more=line('response_item',message('user','new'))
            path.write_text(base+more[:4])
            saved,first,_=run()
            self.assertEqual(run(saved)[1:],(first,[]))
            with path.open('a') as f:
                f.write(more[4:]+line('response_item',message('assistant','ok')))
                f.write(line('event_msg',dict(type='token_count',info=dict(total_token_usage=usage(7)))))
            resumed,report,seen=run(saved)
            self.assertEqual(seen,['new','ok'])
            self.assertEqual(report,run()[1])
            self.assertIn('old',run(saved,'o200k')[2])
            path.write_text(base.replace('old','xxx'))
            self.assertEqual(run(resumed)[1],run()[1])
            self.assertIn('xxx',run(saved)[2])
