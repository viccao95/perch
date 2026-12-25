import base64, json, os, sqlite3, subprocess, tempfile, time, unittest, uuid
from pathlib import Path
from unittest.mock import patch
from Sources import bridge


class ColdStart(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.sock = self.root/'pipes'
        self.session = str(uuid.uuid4())
        self.token = base64.b64encode(str(self.root).encode()).decode()
        for key, value in dict(ROOT=self.root, HOME=self.root, SOCK=self.sock, TOKEN=self.token).items():
            p = patch.object(bridge, key, value)
            p.start()
            self.addCleanup(p.stop)
        (self.root/'.codex').mkdir()
        with sqlite3.connect(self.root/'.codex/state_5.sqlite') as db:
            db.execute('create table threads(id,created_at,cwd,archived)')
            db.execute('insert into threads values(?,?,?,0)',(self.session,int(time.time()),str(self.root)))
        self.event = dict(tool_name='Bash',hook_event_name='PreToolUse',cwd=str(self.root),
                          session_id=self.session,tool_input={'command':'echo sample'})

    def test_only_new_workspace_sessions(self):
        self.assertIn('hookSpecificOutput',bridge.hook(self.event))
        self.assertEqual(bridge.hook(dict(self.event,cwd='/')), {})
        self.assertEqual(bridge.hook(dict(self.event,session_id=str(uuid.uuid4()))), {})
        self.assertEqual(bridge.hook(dict(self.event,tool_input=dict(command='pwd',tty=True))), {})
        with patch.object(time,'time',return_value=time.time()+61):
            self.assertEqual(bridge.hook(self.event), {})

    def test_backlog_over_pipe_capacity(self):
        self.check_attach("printf '%070000d' 0; echo first", b'0'*(65536-6)+b'first\n')

    def test_first_line_before_attach(self):
        self.check_attach("echo first", b'first\n')

    def check_attach(self,command,expected):
        import select, sys
        bridge.private()
        program = """import sys
from pathlib import Path
from Sources import bridge
bridge.HOME=bridge.ROOT=Path(sys.argv[1])
bridge.SOCK=bridge.HOME/'pipes'
import os
os.chdir(bridge.ROOT)
sys.exit(bridge.relay(sys.argv[2],sys.argv[3]+"; read x; echo last"))
"""
        with subprocess.Popen([sys.executable,'-B','-c',program,str(self.root),self.session,command],
                              stdout=subprocess.PIPE,stdin=subprocess.PIPE) as p:
            try:
                self.assertEqual(p.stdout.readline()[-6:],b'first\n')
                pipe=self.sock/(self.session+'.fifo')
                os.mkfifo(pipe,0o600)
                fd=os.open(pipe,os.O_RDWR|os.O_NONBLOCK)
                self.addCleanup(os.close,fd)
                self.assertTrue(select.select([fd],[],[],2)[0],'no delayed attach')
                data=bridge.packets(fd)
                first=next(data)
                self.assertEqual(base64.b64decode(next(data)['chunk']),expected)
                self.assertIsNone(p.poll())
                p.stdin.write(b'ok\n')
                p.stdin.flush()
                self.assertEqual(p.stdout.readline(),b'last\n')
                self.assertEqual(p.wait(timeout=2),0)
                last,done=next(data),next(data)
                self.assertEqual(base64.b64decode(last['chunk']),b'last\n')
                self.assertEqual((last['id'],done['id'],done['exit']),(first['id'],first['id'],0))
            finally:
                if p.poll() is None:p.kill()
