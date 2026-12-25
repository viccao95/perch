import json, sqlite3, tempfile, unittest
from pathlib import Path
from unittest.mock import patch
from Sources import bridge

class SessionHealth(unittest.TestCase):
    def test_only_selected_thread_reports_transport_and_recovery(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(bridge,'HOME',Path(tmp)):
            path=Path(tmp)/'.codex'
            path.mkdir()
            with sqlite3.connect(path/'logs_2.sqlite') as db:
                db.execute('create table logs(thread_id,ts,ts_nanos,level,target,feedback_log_body)')
                db.executemany('insert into logs values(?,?,?,?,?,?)',[
                    ('other',6011,0,'WARN','codex_core::responses_retry','secret'),
                    ('here',6000,0,'ERROR','codex_api::endpoint::responses_websocket','secret'),
                    ('here',6000,300000,'WARN','codex_core::responses_retry','secret'),
                    ('here',6003,0,'DEBUG','codex_core::stream_events_utils','secret'),
                    ('here',6004,0,'ERROR','codex_models_manager::manager','secret')])
            h=bridge.SessionHealth()
            result=h.snapshot('here',6012)
            self.assertNotIn('secret',json.dumps(result))
            row=result['minutes'][0]
            self.assertEqual((row['count'],row['reply']),(1,6003))
            self.assertLess(row['retry'],row['reply'])
            self.assertEqual(h.snapshot('here',6012),result)
            self.assertEqual(h.snapshot('missing',6012)['minutes'],[])

    def test_diagnostic_streak_and_account_error_reset(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(bridge,'HOME',Path(tmp)):
            home=Path(tmp)/'.codex'
            home.mkdir()
            with sqlite3.connect(home/'logs_2.sqlite') as db:
                db.execute('create table logs(thread_id,ts,ts_nanos,level,target,feedback_log_body)')
                db.executemany("insert into logs values ('test',?,0,'ERROR','codex_api::endpoint::responses_websocket','failed to connect PRIVATE')",[(6000,),(6005,),(6011,)])
            h=bridge.SessionHealth()
            snapshot=h.snapshot('test',6012)
            self.assertEqual(snapshot['transport'],[6000,6005,6011])
            self.assertNotIn("PRIVATE",json.dumps(snapshot))
            h.signal('event_msg',dict(type='error',codex_error_info='usage_limit_reached'),6013)
            self.assertFalse(h.snapshot('test',6014)['transport'])

    def test_background_activity(self):
        h=bridge.SessionHealth()
        for kind,running in [('task_started',True),('stream_error',True),('turn_aborted',False),
                             ('task_started',True),('task_complete',False)]:
            h.signal('event_msg',{'type':kind},6100)
            self.assertEqual(h.active,running)

    def test_transport_streak(self):
        h=bridge.SessionHealth()
        def event(t,message):
            h.signal("event_msg",dict(type="stream_error",message=message),t)
        for i in range(3):event(6000+i,"connection reset by peer")
        self.assertEqual(h.snapshot("here",6004)["transport"],[6000,6001,6002])
        for msg in ["HTTP 429","unauthorized","quota","HTTP 503 connection reset","unknown","stream disconnected: 401"]:
            event(6005,msg)
            self.assertEqual(h.snapshot("here",6006)["transport"],[])
            event(6007,"stream disconnected before completion")
        h.signal("event_msg",dict(type="agent_message"),6008)
        self.assertEqual(h.snapshot("here",6010)["transport"],[])

    def test_health(self):
        ledger=bridge.SessionHealth()
        ledger.signal('response_item',dict(type='message',role='user'),6001)
        ledger.signal('event_msg',dict(type='exec_command_end',exit_code=1),6002)
        self.assertEqual(list(ledger.health.values()),[])
        ledger.signal('event_msg',dict(type='stream_error',message='private'),6003)
        ledger.signal('response_item',dict(type='message',role='assistant'),6010)
        self.assertEqual(list(ledger.health.values()),[dict(minute=100,reply=6010,retry=6003,failure=0,count=1)])
        ledger.signal('event_msg',dict(type='error',codex_error_info={'responseStreamDisconnected':{}}),6010.9)
        self.assertGreater(list(ledger.health.values())[0]['failure'],6010)
        for i in range(101,140):
            ledger.signal('event_msg',dict(type='agent_message'),i*60)
        self.assertEqual(len(list(ledger.health.values())),30)

    def test_health_tail_without_tokens_or_proxy(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(bridge,'HOME',Path(tmp)),patch.object(bridge,'ROOT',Path(tmp).resolve()):
            home=Path(tmp)/'.codex'
            folder=home/'sessions'
            folder.mkdir(parents=True)
            file=folder/'sample.jsonl'
            with sqlite3.connect(home/'state_5.sqlite') as db:
                db.execute('create table threads(id,archived,cwd,rollout_path)')
                db.execute('insert into threads values(?,0,?,?)',('here',tmp,str(file)))
            tail=bridge.ActivityTail('here')
            file.write_text(json.dumps(dict(timestamp='1970-01-01T01:40:01Z',type='event_msg',payload=dict(type='stream_error',message='secret')))+'\n')
            self.assertIsNone(tail.poll(health_only=True))
            report=tail.health.snapshot('here',6010)
            self.assertFalse(report['diagnostics'])
            self.assertEqual(report['minutes'][0]['retry'],6001)
            self.assertNotIn('secret',json.dumps(report))
            self.assertTrue(tail.readable)
            file.unlink()
            with self.assertRaises(OSError):tail.poll()
            self.assertFalse(tail.readable)

    def test_push_is_desktop_only(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(bridge,'HOME',Path(tmp)):
            from datetime import datetime,timezone
            now=1700000000
            d=Path(tmp)/'Library/Logs/com.openai.codex'/datetime.fromtimestamp(now).strftime('%Y/%m/%d')
            d.mkdir(parents=True)
            f=d/'codex-desktop-demo-t0-1.log'
            f.write_text(''.join(datetime.fromtimestamp(now-i,timezone.utc).isoformat()+
                ' info [electron-message-handler] chatgpt_pubsub_transport_'+kind+' secret\n'
                for i,kind in [(5,'closed'),(1,'opened')]))
            self.assertEqual(bridge.push_times(now),dict(closed=now-5,opened=now-1))
            self.assertEqual(bridge.SessionHealth().snapshot('here',now)['minutes'],[])
