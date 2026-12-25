"""Perch SSH bridge. Uses only the current user's private local output pipes."""
_en = globals().get('perchEnglish', False)
import os,sys,json,time,stat,subprocess,selectors,socket,shlex,sqlite3,re,tempfile,base64,hashlib,uuid,glob,signal
from pathlib import Path
from datetime import datetime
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
    def send(self,raw,deadline=0):
        key=uuid.uuid4().hex.encode()
        for offset in range(0,len(raw),2880):
            end=offset+2880
            line=key+(b'.' if end>=len(raw) else b'+')+base64.b64encode(raw[offset:end])+b'\n'
            try:os.write(self.fd,line)
            except BlockingIOError:
                import select
                remaining=deadline-time.monotonic()
                if remaining<=0 or not select.select([], [self.fd], [], remaining)[1]:raise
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

def recent_session(session):
    # Never wait for a locked or incomplete Codex index in PreToolUse.
    try:
        url=(HOME/'.codex/state_5.sqlite').as_uri()+'?mode=ro'
        with sqlite3.connect(url,uri=True,timeout=.05) as db:
            row=db.execute("SELECT created_at,cwd FROM threads WHERE id=? AND archived=0",(session,)).fetchone()
        return bool(row and 0<=time.time()-int(row[0])<60 and Path(row[1]).resolve().is_relative_to(ROOT))
    except (sqlite3.Error,OSError,ValueError,TypeError,RuntimeError):
        return False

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
    if sock is None:
        if not recent_session(session):return {}
    else:sock.close()
    # Run inside the original invocation's sandbox. Keep approval and tty handling with Codex.
    args=[PYTHON,'-I','-B',str(TARGET),TOKEN,'relay-hook',session,cmd]
    return {'hookSpecificOutput':{'hookEventName':'PreToolUse','permissionDecision':'allow','updatedInput':{'command':shlex.join(args)}}}

def relay(session,cmd):
    shell=os.environ.get('SHELL','/bin/bash')
    if shell not in ('/bin/bash','/bin/sh','/bin/zsh','/usr/bin/bash','/usr/bin/zsh'):shell='/bin/bash'
    if not Path.cwd().is_relative_to(ROOT) or os.isatty(1):os.execl(shell,shell,'-c',cmd)
    def connect():
        try:return receiver(session)
        except OSError:return None
    sock=connect()
    if not sock and not recent_session(session):os.execl(shell,shell,'-c',cmd)
    token=uuid.uuid4().hex
    start=time.time()
    deadline=time.monotonic()+30
    retry=0
    pending=bytearray()
    def send(until=0,**d):
        if sock:
            try:sock.send(json.dumps(dict(id=token,**d),ensure_ascii=False).encode(),until)
            except OSError:pass
    def announce():
        send(cmd=cmd,cwd=os.getcwd(),start=start)
    announce()
    p=subprocess.Popen([shell,'-c',cmd],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    sel=selectors.DefaultSelector()
    sel.register(p.stdout,selectors.EVENT_READ,1)
    sel.register(p.stderr,selectors.EVENT_READ,2)
    try:
        while sel.get_map():
            now=time.monotonic()
            if not sock and retry<=now:
                if now>=deadline:
                    pending.clear()
                    retry=float('inf')
                else:
                    retry=now+.2
                    sock=connect()
                    if sock:
                        announce()
                        if pending:send(until=time.monotonic()+.1,chunk=base64.b64encode(pending).decode())
                        pending.clear()
            for k,_ in sel.select(.1):
                chunk=os.read(k.fd,16384)
                if not chunk:
                    sel.unregister(k.fd);continue
                if sock:send(chunk=base64.b64encode(chunk).decode())
                elif time.monotonic()<deadline:
                    pending.extend(chunk)
                    del pending[:-65536]
                while chunk:chunk=chunk[os.write(k.data,chunk):]
            if p.poll() is not None and not sel.select(0):break
        rc=p.wait()
        return rc if rc>=0 else 128-rc
    finally:
        if p.poll() is None:p.terminate()
        send(exit=p.wait())
        if sock:sock.close()

def dbrows(session=None):
    db=HOME/'.codex/state_5.sqlite'
    if not db.exists():return []
    with sqlite3.connect(db.as_uri()+'?mode=ro',uri=True,timeout=1) as c:
        sql="SELECT id,coalesce(nullif(name,''),title),cwd FROM threads WHERE archived=0 AND (cwd=? OR cwd LIKE ?)"
        args=(str(ROOT),str(ROOT)+'/%')
        if session is not None:
            rows=c.execute(sql+" AND id=?",args+(session,))
        else:
            rows=c.execute(sql+" ORDER BY updated_at DESC LIMIT 300",args)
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
                if event.get('type') in ('task_complete','turn_aborted','turn_failed'):return {}
                if event.get('type')=='task_started':return dict(turn=turn)
                item=event.get('item') or event
                if item.get('type') in ('UserMessage','user_message'):return dict(turn=turn)
                if item.get('type')=='AgentMessage' and item.get('phase')=='commentary':
                    text=' '.join(v['text'] for v in item.get('content',[]) if isinstance(v,dict) and isinstance(v.get('text'),str))
                    return dict(turn=turn,step=item.get('id') or record['timestamp'],label=' '.join(text.split())[:200])
            except (KeyError,AttributeError,TypeError,ValueError,RecursionError):continue
    except (OSError,RuntimeError,ValueError,sqlite3.Error,TypeError):pass
    return {}

def skill_payload(p):
    # Forward only the selected identifiers, catalog names or a bounded instruction block.
    if p.get("type")=="function_call_output" and p.get("name")=="send_message_to_thread":
        text=p.get("output")
        if not isinstance(text,str) or not text.startswith("<codex_delegation>"):return
        message=text.partition("<input>")[2].rpartition("</input>")[0]
        message=message.strip()
        if message.startswith("\x60") or re.match(r"^(?:echo|printf|export|env|cat|sh|bash|zsh|cd)\s",message):return
        # Preserve gaps between tokens without forwarding private prose.
        cue=re.match(r"(?i)^(?:(?:请)?(?:使用|用|调用)|(?:please\s+)?use)\s+",message)
        last=cue.end() if cue else 0
        parts=[]
        for match in re.finditer(r"(?:^|[\s(\[，。])\$([a-z][a-z0-9_-]*(?::[a-z][a-z0-9_-]*)?)(?![A-Za-z0-9_:/.-])",message):
            if len(match[1])>80:continue
            if message[last:match.start(1)-1].strip():parts.append("…")
            parts.append("$"+match[1])
            last=match.end()
            if len(parts)>=20:break
        if parts:
            requested=" ".join(parts)
            return dict(type=p["type"],name=p["name"],output="<codex_delegation><input>"+requested+"</input></codex_delegation>")
    if p.get("type")!="message" or p.get("role") not in ("developer","user"):return
    parts=[]
    for part in p.get("content") or []:
        if not isinstance(part,dict) or part.get("type")!="input_text":continue
        text=part.get("text")
        if not isinstance(text,str):continue
        if p["role"]=="developer" and text.startswith("<skills_instructions>"):
            names=re.findall(r"(?m)^- ([a-zA-Z0-9_.:-]{1,80}): \(file: .*SKILL\.md",text)
            clean="<skills_instructions>\n"+("### Available skills\n" if "### Available skills" in text else "")
            clean+="\n".join("- "+n+": (file: SKILL.md)" for n in names[:300])
        elif p["role"]=="user" and text.startswith("<skill>"):
            match=re.fullmatch(r"<skill>\s*<name>([\w.:-]{1,80})</name>\s*<path>([^<>\n]{1,512}/SKILL\.md)</path>\s*(.*?)\s*</skill>\s*",text,re.S)
            if not match:continue
            name,path,body=match.groups()
            clean=f"<skill><name>{name}</name><path>{path}</path>{body[:16000]}</skill>"
        else:continue
        parts.append(dict(type="input_text",text=clean))
    if parts:return dict(type="message",role=p["role"],content=parts)

def public_activity(record):
    """Only forward public timeline items. Do not ship raw responses or image data."""
    if not isinstance(record,dict):return
    if record.get("type")=="response_item":
        p=record.get("payload")
        if not isinstance(p,dict):return
        skill=skill_payload(p)
        if skill:return dict(type="perch_skill",timestamp=record.get("timestamp",""),payload=skill)
        if not isinstance(p.get("call_id"),str):return
        kind=p.get("type")
        if kind=="custom_tool_call" and p.get("name")=="exec":fields=("name","input")
        elif kind=="function_call" and p.get("name") in ("wait","request_user_input_async","spawn_agent","followup_task","send_message","wait_agent","list_agents","interrupt_agent"):fields=("name","arguments")
        elif kind in ("custom_tool_call_output","function_call_output"):fields=("output",)
        else:return
        data=dict(type=kind,call_id=p["call_id"])
        for key in fields:
            v=p.get(key)
            if isinstance(v,list):
                texts=[i["text"] for i in v if isinstance(i,dict) and isinstance(i.get("text"),str) and not i["text"].startswith("data:")]
                data["omitted_parts"]=len(v)-len(texts)
                v="\n".join(texts)
            if isinstance(v,str) and not v.startswith("data:"):
                if len(v)>16000:data["shortened"]=True
                data[key]=v[:16000]
        return dict(type="response_item",timestamp=record.get("timestamp",""),payload=data)
    if record.get("type")!="event_msg":return
    p=record.get("payload")
    if not isinstance(p,dict) or p.get("type") not in ("item_completed","task_started","task_complete","turn_aborted","turn_failed"):return
    event={k:p[k] for k in ("type","turn_id","started_at_ms","completed_at_ms") if k in p}
    if p["type"]=="item_completed":
        i=p.get("item")
        if not isinstance(i,dict):return
        kind=i.get("type")
        fields={
            "CommandExecution":("process_id","command","exit_code","aggregated_output","cwd","stdout"),
            "McpToolCall":("server","tool","arguments","result","error"),
            "SubAgentActivity":("kind","agent_thread_id","agent_path","model"),
            "FileChange":("changes","stdout","stderr"),
            "ImageView":("path",),
            "Extension":("kind","query","action","results","revisedPrompt","revised_prompt","failure")
        }
        if kind in ("UserMessage","AgentMessage"):
            if kind=="AgentMessage" and i.get("phase")!="commentary":return
            texts=[x["text"] for x in i.get("content",[]) if isinstance(x,dict) and isinstance(x.get("text"),str)]
            if not texts:return
            item=dict(type=kind,id=i.get("id"),phase=i.get("phase"),message=texts[-1].split("# My request:")[-1][:300])
        elif kind in fields:
            if kind=="Extension" and i.get("kind") not in ("web.search","image_gen.generation"):return
            item={k:i[k] for k in ("type","id","duration","status")+fields[kind] if k in i}
            if kind=="CommandExecution":
                for key in ("stdout","aggregated_output"):
                    if isinstance(item.get(key),str):item[key]=item[key][-64000:]
        else:return
        event["item"]=item
    return dict(type="event_msg",timestamp=record.get("timestamp",""),payload=event)


class SessionHealth:
    """Short-lived numeric observations for one selected conversation."""
    def __init__(self):
        self.health={}
        self.transport=[]
        self.reset_at=0
        self.active=False

    def signal(self,kind,p,stamp):
        t = p.get('type')
        if kind=='event_msg':
            if t=='task_started':
                self.active=True
                self.transport=[]
                self.reset_at=stamp
            if t in ('turn_failed','turn_aborted','task_complete'):self.active=False
        if kind == 'response_item' and t == 'message' and p.get('role') == 'assistant':
            field = 'reply'
        elif kind == 'event_msg' and t in ('agent_message','raw_response_completed'):
            field = 'reply'
        elif kind == 'event_msg' and t == 'stream_error':
            field = 'retry'
        elif kind == 'event_msg' and t == 'error':
            self.transport=[]
            self.reset_at=stamp
            code = p.get('codex_error_info')
            if isinstance(code,dict):
                code = next(iter(code),None)
            if code not in (
                    'response_stream_connection_failed','response_stream_disconnected','http_connection_failed',
                    'responseStreamConnectionFailed','responseStreamDisconnected','httpConnectionFailed'):
                return
            field = 'failure'
        else:
            return
        if field=="retry" and self.network_error(p.get("message","")):
            self.transport=(self.transport+[stamp])[-3:]
        else:
            self.transport=[]
            self.reset_at=stamp
        minute = int(stamp)//60
        bucket = self.health.setdefault(minute,dict(minute=minute,reply=0,retry=0,failure=0,count=0))
        bucket[field] = max(bucket[field],stamp)
        if field != 'reply':
            bucket['count'] += 1
        if len(self.health)>30:
            del self.health[min(self.health)]

    @staticmethod
    def network_error(message):
        if not isinstance(message,str) or re.search(r'(?i)\b[45]\d\d\b|unauth|quota|rate.limit|forbidden|overload|server error|certificat|billing|login|denied|unsupported|policy',message):
            return False
        return bool(re.search(r'(?i)stream disconnected|connection reset|broken pipe|failed to connect|network is unreachable|connection timed out|reset without closing handshake',message))

    def record(self,event):
        try:
            stamp=datetime.fromisoformat(event['timestamp'].replace('Z','+00:00')).timestamp()
            self.signal(event['type'],event['payload'],stamp)
        except (ValueError,KeyError,AttributeError,OverflowError,OSError,TypeError):
            pass

    def snapshot(self,session,now):
        first=int(now)//60-29
        rows={k:v.copy() for k,v in self.health.items() if k>=first}
        path=HOME/'.codex/logs_2.sqlite'
        result=dict(diagnostics=False,active=self.active)
        # Classify WebSocket errors locally. Only numeric evidence leaves this reader.
        try:
            with sqlite3.connect(path.as_uri()+'?mode=ro',uri=True,timeout=.1) as db:
                db.create_function('transport_error',1,self.network_error)
                events=db.execute("""SELECT ts,ts_nanos,target,
                    CASE WHEN target='codex_api::endpoint::responses_websocket' AND level='ERROR'
                    THEN transport_error(substr(feedback_log_body,-1024)) END FROM logs
                    WHERE thread_id=? AND ts>=? AND ts<=? AND
                    (target='codex_core::stream_events_utils' OR
                     (level IN ('WARN','ERROR') AND target IN
                     ('codex_core::responses_retry','codex_api::endpoint::responses_websocket')))
                    ORDER BY ts DESC,ts_nanos DESC LIMIT 2000""",(session,first*60,now+1)).fetchall()
            result['diagnostics']=True
        except sqlite3.Error:
            events=[]
        counts={}
        recent=[]
        cutoff=self.reset_at
        for second,nanos,target,eligible in events:
            if eligible==0:cutoff=max(cutoff,second+nanos/1e9)
            if eligible and len(recent)<3:recent.append(second+nanos/1e9)
            minute=second//60
            bucket=rows.setdefault(minute,dict(minute=minute,reply=0,retry=0,failure=0,count=0))
            field='reply' if target.endswith('stream_events_utils') else 'retry' if target.endswith('responses_retry') else 'failure'
            bucket[field]=max(bucket[field],second+nanos/1e9)
            if field!='reply':
                pair=counts.setdefault(minute,[0,0])
                pair[int(field=='retry')]+=1
                bucket['count']=max(bucket['count'],*pair)
        cutoff=max(cutoff,max((v['reply'] for v in rows.values()),default=0))
        # Prefer the stronger source. Never count one retry twice.
        result['transport']=max(([t for t in source if cutoff<t<=now and now-t<=90]
                                 for source in (self.transport,recent[::-1])),key=len)
        result['minutes']=[rows[k] for k in sorted(rows) if first<=k<=first+29]
        return result

class ActivityTail:
    def __init__(self,session):
        self.session=session
        self.more=False
        self.pos=None
        self.identity=None
        self.calls=set()
        self.skip=False

        self.health=SessionHealth()
        self.readable=False

    def poll(self,health_only=False):
        self.readable=False
        home=HOME/'.codex'
        with sqlite3.connect((home/'state_5.sqlite').as_uri()+'?mode=ro',uri=True,timeout=.1) as db:
            row=db.execute("SELECT rollout_path,cwd FROM threads WHERE id=? AND archived=0",(self.session,)).fetchone()
        if not row or (not health_only and not Path(row[1]).resolve().is_relative_to(ROOT)):return
        path=Path(row[0]).resolve(strict=True)
        if path.suffix!='.jsonl' or not path.is_relative_to((home/'sessions').resolve(strict=True)):return
        with os.fdopen(os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK),'rb') as f:
            st=os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid():return
            self.readable=True
            identity=(st.st_dev,st.st_ino)
            if self.identity!=identity or self.pos is None or self.pos>st.st_size:
                self.health=SessionHealth()
                self.calls.clear()
                self.identity=identity
                self.pos=max(0,st.st_size-4*1024*1024)
                self.skip=self.pos>0
            f.seek(self.pos)
            start=self.pos
            batch=bytearray()
            while f.tell()-start<4*1024*1024 and len(batch)<256*1024:
                raw=f.readline(1024*1024)
                if not raw:break
                if not raw.endswith(b'\n'):
                    if len(raw)<1024*1024:break
                    self.skip=True;self.pos=f.tell();continue
                self.pos=f.tell()
                if self.skip:self.skip=False;continue
                if b'"event_msg"' not in raw and b'"response_item"' not in raw:continue
                try:
                    record=json.loads(raw)
                    self.health.record(record)
                    if health_only:continue
                    event=public_activity(record)
                    if not event:continue
                    if event["type"]=="response_item":
                        payload=event["payload"]
                        key=payload["call_id"]
                        if payload["type"].endswith("_output"):
                            if key not in self.calls:continue
                            self.calls.remove(key)
                        else:
                            if len(self.calls)>=64:self.calls.clear()
                            self.calls.add(key)
                    encoded=json.dumps(event,ensure_ascii=False).encode()
                    if len(encoded)>256*1024:
                        i=event["payload"]["item"]
                        meta={k:i[k] for k in ("type","id","server","tool","status","duration","kind") if k in i}
                        if i["type"]=="CommandExecution":continue
                        event["payload"]["item"]=dict(meta,omitted=True)
                        encoded=json.dumps(event).encode()
                    if len(encoded)<256*1024:batch.extend(encoded+b'\n')
                except (ValueError,TypeError,KeyError,RecursionError):continue
            self.more=self.pos<st.st_size and len(batch)>=256*1024
            if batch:return base64.b64encode(batch).decode('ascii')


    def report(self):
        if not self.readable:return dict(minutes=[],diagnostics=False,failed=True)
        return self.health.snapshot(self.session,time.time())


def push_times(now):
    # Global desktop notifications cannot be attributed to any one conversation.
    marks={}
    for day in {datetime.fromtimestamp(t).date() for t in (now,now-1800)}:
        folder=HOME/'Library/Logs/com.openai.codex'/day.strftime('%Y/%m/%d')
        for path in folder.glob('codex-desktop-*-t0-*.log'):
            try:
                st=path.lstat()
                if not stat.S_ISREG(st.st_mode) or st.st_mtime<now-1800:continue
                with path.open('rb') as f:
                    f.seek(max(0,st.st_size-65536))
                    for line in f:
                        match=re.match(rb'^(\S+) (?:info|warning) \[electron-message-handler\] chatgpt_pubsub_transport_(closed|opened) ',line)
                        if match:
                            ts=datetime.fromisoformat(match[1].decode().replace('Z','+00:00')).timestamp()
                            key=match[2].decode()
                            if now-1800<=ts<=now:marks[key]=max(marks.get(key,0),ts)
            except (OSError,ValueError,OverflowError):pass
    return marks


def local_health(session):
    tail=ActivityTail(session)
    while os.read(0,4096):
        try:tail.poll(health_only=True)
        except (OSError,RuntimeError,ValueError,sqlite3.Error,TypeError):tail.readable=False
        emit(**tail.report(),**push_times(time.time()))



def watch(session,history=False):
    private()
    dest=SOCK/(sid(session)+'.fifo')
    if not dbrows(session):raise ValueError(('Session outside current workspace' if _en else '会话不在当前工作区'))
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
    emit(ready=True,syncing=history)
    syncing=history
    tail=ActivityTail(session) if history else None
    last=0;beat=time.monotonic();read_at=0
    if history:os.set_blocking(0,False)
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
            if tail and (tail.more or now-read_at>.8):
                read_at=now
                try:
                    activity=tail.poll()
                    if tail.readable and (activity or syncing):
                        emit(activity=activity,more=tail.more)
                        syncing=tail.more
                except (OSError,RuntimeError,ValueError,sqlite3.Error,TypeError):pass
                try:
                    if os.read(0,4096):emit(health=tail.report())
                except BlockingIOError:pass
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
    if sys.argv[1]=='--health':
        return local_health(sid(sys.argv[2]))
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
    elif op=='watch':watch(sid(sys.argv[2]),sys.argv[3:]==['activity'])
    elif op=='index':emit(rows=dbrows(sid(sys.argv[2]) if len(sys.argv)>2 else None))
    elif op=='files':emit(**files(json.load(sys.stdin)))

if __name__=='__main__':
    try:main()
    except (BrokenPipeError,KeyboardInterrupt):os._exit(0)
    except Exception as e:
        emit(error=str(e)[:300]);sys.exit(1)
