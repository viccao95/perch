"""Perch SSH bridge. Uses only the current user's private local output pipes."""
_en = globals().get('perchEnglish', False)
import os,sys,json,time,stat,subprocess,selectors,socket,shlex,sqlite3,re,tempfile,base64,hashlib,uuid,glob,signal
from pathlib import Path
HOME=Path.home()
ROOT=None
TOKEN=None
TARGET=HOME/'.local/share/perch/bridge.py'
HOOKS=HOME/'.codex/hooks.json'
SOCK=Path('/tmp')/('perch-'+str(os.getuid()))
PYTHON='/usr/bin/python3'
legacy=HOME/'.local/share/codex-companion/bridge.py'
try:
    if legacy.is_file() and HOOKS.is_file() and str(legacy) in HOOKS.read_text():
        SOCK=Path('/tmp')/('cc32-'+str(os.getuid()))
except (OSError,UnicodeError):pass
LIMIT=2*1024*1024

def emit(**v):
    print(json.dumps(v,ensure_ascii=True),flush=True)

def private():
    SOCK.mkdir(mode=0o700,exist_ok=True)
    st=SOCK.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:
        raise PermissionError('unsafe socket directory')

def sid(s):
    return str(uuid.UUID(s))

def install(source):
    cmd=shlex.join([PYTHON,'-I','-B',str(TARGET),TOKEN,'hook'])
    config=dict(matcher='Bash',hooks=[dict(type='command',command=cmd,timeout=3)])
    if HOOKS.is_symlink() or TARGET.is_symlink():raise ValueError('symlink')
    old=HOOKS.read_bytes() if HOOKS.exists() else b'{}'
    data=json.loads(old)
    pre=data.setdefault('hooks',{}).setdefault('PreToolUse',[])
    if not isinstance(pre,list):raise ValueError('invalid PreToolUse')
    pre[:]=[x for x in pre if x!=config]
    if source:
        if TARGET.exists() and TARGET.read_bytes()!=source:raise ValueError('existing helper differs')
        TARGET.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
        if not TARGET.exists():
            with TARGET.open('xb') as f:f.write(source)
        TARGET.chmod(0o600)
        pre.append(config)
    if HOOKS.exists() and HOOKS.read_bytes()!=old:raise ValueError('config changed')
    with tempfile.NamedTemporaryFile(dir=HOOKS.parent,delete=False) as f:
        f.write(json.dumps(data,ensure_ascii=False,indent=2).encode()+b'\n')
    os.replace(f.name,HOOKS)
    if not source and TARGET.is_file() and TARGET.read_bytes()==Path(__file__).read_bytes():TARGET.unlink()
    emit(installed=bool(source))

class Writer:
    def __init__(self,fd):
        self.fd=fd
    def close(self):
        os.close(self.fd)
    def send(self,raw):
        key=uuid.uuid4().hex.encode()
        for offset in range(0,len(raw),2880):
            end=offset+2880
            line=key+(b'.' if end>=len(raw) else b'+')+base64.b64encode(raw[offset:end])+b'\n'
            os.write(self.fd,line)

def receiver(session):
    private()
    dest=SOCK/(sid(session)+'.fifo')
    try:
        st=dest.lstat()
        if not stat.S_ISFIFO(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:return None
        fd=os.open(dest,os.O_WRONLY|os.O_NONBLOCK|os.O_NOFOLLOW)
        if os.fstat(fd).st_ino!=st.st_ino:
            os.close(fd)
            return None
        return Writer(fd)
    except OSError:return None

def packets(fd):
    sel=selectors.DefaultSelector()
    sel.register(fd,selectors.EVENT_READ)
    buf=bytearray()
    pieces={}
    while True:
        if not sel.select(.15):
            yield None
            continue
        buf.extend(os.read(fd,65536))
        while b'\n' in buf:
            idx=buf.index(10)
            line=bytes(buf[:idx])
            del buf[:idx+1]
            key=line[:32]
            try:
                if len(pieces)>64:pieces.clear()
                raw=pieces.setdefault(key,bytearray())
                raw.extend(base64.b64decode(line[33:],validate=True))
                if len(raw)>256000:
                    pieces.pop(key,None)
                    continue
                if line[32:33]==b'.':
                    pieces.pop(key,None)
                    yield json.loads(raw)
            except (ValueError,UnicodeError):pass

def hook(event):
    if event.get('tool_name')!='Bash' or event.get('hook_event_name')!='PreToolUse':return {}
    tool=event.get('tool_input',{})
    cmd=tool.get('command')
    if not isinstance(cmd,str) or not cmd or len(cmd.encode())>48000 or str(TARGET) in cmd or tool.get('tty'):return {}
    if not Path(event['cwd']).resolve().is_relative_to(ROOT):return {}
    session=sid(event['session_id'])
    sock=receiver(session)
    if sock is None:
        # Some clients provide a child transcript while session_id is the parent.
        for candidate in (event.get('agent_id'),Path(event.get('transcript_path') or '').stem[-36:]):
            try:child=sid(str(candidate))
            except ValueError:continue
            if child==session:continue
            sock=receiver(child)
            if sock is not None:
                session=child
                break
    if sock is None:return {}
    sock.close()
    # Run inside the original invocation's sandbox. Keep approval and tty handling with Codex.
    args=[PYTHON,'-I','-B',str(TARGET),TOKEN,'relay-hook',session,cmd]
    return {'hookSpecificOutput':{'hookEventName':'PreToolUse','permissionDecision':'allow','updatedInput':{'command':shlex.join(args)}}}

def relay(session,cmd):
    shell=os.environ.get('SHELL','/bin/bash')
    if shell not in ('/bin/bash','/bin/sh','/bin/zsh','/usr/bin/bash','/usr/bin/zsh'):shell='/bin/bash'
    sock=None
    if Path.cwd().is_relative_to(ROOT) and not os.isatty(1):
        try:sock=receiver(session)
        except OSError:pass
    if not sock:os.execl(shell,shell,'-c',cmd)
    token=uuid.uuid4().hex
    def send(**d):
        try:sock.send(json.dumps(dict(id=token,**d),ensure_ascii=False).encode())
        except OSError:pass
    send(cmd=cmd,cwd=os.getcwd(),start=time.time())
    p=subprocess.Popen([shell,'-c',cmd],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    sel=selectors.DefaultSelector()
    sel.register(p.stdout,selectors.EVENT_READ,1)
    sel.register(p.stderr,selectors.EVENT_READ,2)
    try:
        while sel.get_map():
            for k,_ in sel.select(.1):
                chunk=os.read(k.fd,16384)
                if not chunk:
                    sel.unregister(k.fd);continue
                send(chunk=base64.b64encode(chunk).decode())
                while chunk:chunk=chunk[os.write(k.data,chunk):]
            if p.poll() is not None and not sel.select(0):break
        rc=p.wait()
        return rc if rc>=0 else 128-rc
    finally:
        if p.poll() is None:p.terminate()
        send(exit=p.wait())
        sock.close()

def dbrows():
    db=HOME/'.codex/state_5.sqlite'
    if not db.exists():return []
    with sqlite3.connect(db.as_uri()+'?mode=ro',uri=True,timeout=1) as c:
        rows=c.execute("SELECT id,coalesce(nullif(name,''),title),cwd FROM threads WHERE archived=0 AND (cwd=? OR cwd LIKE ?) ORDER BY updated_at DESC LIMIT 300",(str(ROOT),str(ROOT)+'/%'))
        return [dict(id=i,title=(t or '')[:256],cwd=d) for i,t,d in rows if Path(d).resolve().is_relative_to(ROOT)]

def context_at(session,start):
    """Read bounded, public progress metadata only when a command begins."""
    import datetime
    try:
        home=HOME/'.codex'
        with sqlite3.connect((home/'state_5.sqlite').as_uri()+'?mode=ro',uri=True,timeout=.1) as db:
            row=db.execute("SELECT rollout_path,cwd FROM threads WHERE id=? AND archived=0",(session,)).fetchone()
        if not row or not Path(row[1]).resolve().is_relative_to(ROOT):return {}
        path=Path(row[0]).resolve()
        if path.suffix!='.jsonl' or not path.is_relative_to((home/'sessions').resolve(strict=True)):return {}
        with path.open('rb') as f:
            offset=max(0,f.seek(0,2)-256*1024)
            f.seek(offset)
            lines=f.read(256*1024).splitlines()
        if offset:lines=lines[1:]
        for raw in reversed(lines):
            if len(raw)>65536 or b'"event_msg"' not in raw:continue
            try:
                record=json.loads(raw)
                if record.get('type')!='event_msg':continue
                stamp=datetime.datetime.fromisoformat(record['timestamp'].replace('Z','+00:00')).timestamp()
                if stamp>start:continue
                event=record['payload']
                turn=event.get('turn_id')
                if not turn:continue
                if event.get('type') in ('task_complete','turn_aborted'):return {}
                if event.get('type')=='task_started':return dict(turn=turn)
                item=event.get('item') or event
                if item.get('type') in ('UserMessage','user_message'):return dict(turn=turn)
                if item.get('type')=='AgentMessage' and item.get('phase')=='commentary':
                    text=' '.join(v['text'] for v in item.get('content',[]) if isinstance(v,dict) and isinstance(v.get('text'),str))
                    return dict(turn=turn,step=item.get('id') or record['timestamp'],label=' '.join(text.split())[:200])
            except (KeyError,AttributeError,TypeError,ValueError,RecursionError):continue
    except (OSError,RuntimeError,ValueError,sqlite3.Error,TypeError):pass
    return {}

def watch(session):
    private()
    dest=SOCK/(sid(session)+'.fifo')
    if not any(r['id']==session for r in dbrows()):raise ValueError(('Session outside current workspace' if _en else '会话不在当前工作区'))
    s=receiver(session)
    if s:raise ValueError(('This session already has a listener' if _en else '该会话已有监听器'))
    if not dest.exists():
        try:os.mkfifo(dest,0o600)
        except FileExistsError:pass
    st=dest.lstat()
    if not stat.S_ISFIFO(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:raise ValueError('unsafe pipe')
    import fcntl
    fd=os.open(dest,os.O_RDWR|os.O_NONBLOCK|os.O_NOFOLLOW)
    fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
    active={}
    emit(ready=True)
    last=0;beat=time.monotonic()
    try:
        for data in packets(fd):
            if data is not None:
                k=data['id']
                if 'cmd' in data:
                    active[k]=dict(data,buf=bytearray(),dirty=True,context=context_at(session,data["start"]))
                elif k in active:
                    a=active[k]
                    if 'chunk' in data:
                        a['buf'].extend(base64.b64decode(data['chunk']))
                        del a['buf'][:-65536]
                    if 'exit' in data:a['exit']=data['exit']
                    a['dirty']=True
            now=time.monotonic()
            if now-last>.09:
                for k,a in list(active.items()):
                    if a['dirty'] or now-beat>2:
                        emit(id=k,cmd=a['cmd'],cwd=a['cwd'],start=a['start'],**a['context'],output=a['buf'].decode('utf8','replace'),elapsed=round(time.time()-a['start'],1),code=a.get('exit'))
                        a['dirty']=False
                    if 'exit' in a:del active[k]
                last=now
            if now-beat>2:emit(heartbeat=True);beat=now
    finally:
        dest.unlink(missing_ok=True);os.close(fd)

def readfile(path):
    st=path.lstat()
    if not stat.S_ISREG(st.st_mode) or st.st_size>LIMIT:raise ValueError(('Only regular files up to 2 MB are supported' if _en else '仅支持 2 MB 以内的普通文件'))
    with os.fdopen(os.open(path,os.O_RDONLY|os.O_NOFOLLOW),'rb') as f:
        st=os.fstat(f.fileno());raw=f.read(LIMIT+1)
    if len(raw)>LIMIT or b'\0' in raw:raise ValueError(('File too large or not text' if _en else '文件过大或非文本'))
    return raw.decode('utf8'),hashlib.sha256(raw).hexdigest(),st

def files(req):
    rel=Path(req['path'])
    path=ROOT/rel
    if rel.is_absolute() or '..' in rel.parts or path.resolve()!=path or not path.is_relative_to(ROOT) or '.git' in rel.parts:
        raise ValueError(('Outside workspace or symlink' if _en else '超出工作区或包含符号链接'))
    if req['op']=='list':
        rows=[dict(name=e.name,folder=e.is_dir(follow_symlinks=False)) for e in os.scandir(path) if e.name!='.git' and not e.is_symlink() and (e.is_file() or e.is_dir())]
        return dict(items=sorted(rows,key=lambda i:(not i['folder'],i['name'].lower()))[:1500])
    text,rev,st=readfile(path)
    if req['op']=='read':return dict(text=text,rev=rev)
    if req['op']!='save' or not rel.parts:raise ValueError('invalid operation')
    if st.st_uid!=os.getuid() or st.st_nlink!=1 or st.st_mode&0o7000:raise ValueError(('Other owners, special permissions and hard links are not supported' if _en else '不支持其他用户、特殊权限或硬链接文件'))
    raw=req['text'].encode()
    if len(raw)>LIMIT or b'\x00' in raw:raise ValueError(('File too large or not text' if _en else '文件过大或非文本'))
    if rev!=req['rev']:raise ValueError(('Remote file changed. Saving blocked. Copy your draft before reopening.' if _en else '开发机文件已变化，已阻止覆盖。请复制草稿后重新打开。'))
    tmp=None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
            tmp=Path(f.name);f.write(raw);f.flush();os.fsync(f.fileno())
            os.fchown(f.fileno(),-1,st.st_gid);os.fchmod(f.fileno(),stat.S_IMODE(st.st_mode))
        if path.resolve()!=path or readfile(path)[1]!=rev or path.lstat().st_ino!=st.st_ino:raise ValueError(('Remote file changed' if _en else '开发机文件已变化'))
        os.replace(tmp,path)
        return dict(rev=hashlib.sha256(raw).hexdigest())
    finally:
        if tmp:tmp.unlink(missing_ok=True)

def main():
    global TOKEN,ROOT
    TOKEN=sys.argv.pop(1)
    raw=base64.b64decode(TOKEN,validate=True).decode()
    ROOT=Path(raw)
    if raw=='/' or not ROOT.is_absolute() or str(ROOT.resolve(strict=True))!=raw or not ROOT.is_dir():
        raise ValueError('invalid workspace')
    op=sys.argv[1]
    if op=='hook':
        try:print(json.dumps(hook(json.load(sys.stdin))))
        except Exception:print('{}')
    elif op=='install':install(base64.b64decode(sys.stdin.read()))
    elif op=='remove':install(None)
    elif op in ('relay','relay-hook'):
        session=sys.argv[2]
        if op=='relay-hook':
            try:session=sid(os.environ.get('CODEX_THREAD_ID',''))
            except ValueError:pass
        sys.exit(relay(session,sys.argv[3]))
    elif op=='watch':watch(sid(sys.argv[2]))
    elif op=='index':emit(rows=dbrows())
    elif op=='files':emit(**files(json.load(sys.stdin)))

if __name__=='__main__':
    try:main()
    except (BrokenPipeError,KeyboardInterrupt):os._exit(0)
    except Exception as e:
        emit(error=str(e)[:300]);sys.exit(1)
