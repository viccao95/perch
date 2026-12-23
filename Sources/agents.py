"""Read only the selected thread's descendants and public activity summaries."""
_en = globals().get('perchEnglish', False)
import json, sqlite3, time, uuid, datetime
from pathlib import Path

def within(path,base):
    return path == base or base in path.parents

def stamp(value):
    try: return int(datetime.datetime.fromisoformat(value.replace("Z","+00:00")).timestamp())
    except (ValueError,TypeError,AttributeError): return 0

def summary(row,home):
    reply=""
    status="unknown"
    events=[]
    updated=row["updated_at"] or 0
    path=Path(row["rollout_path"] or "").resolve()
    if not any(within(path,home/k) for k in ("sessions","archived_sessions")) or path.suffix!=".jsonl":
        return status,updated,events,reply
    try:
        with path.open("rb") as f:
            size=f.seek(0,2)
            # A long tool result can push the turn start outside the displayed tail.
            offset=max(0,size-384*1024)
            f.seek(offset)
            lines=f.read(384*1024).splitlines()
            if offset and lines:lines=lines[1:]
            if offset and not any(b'"event_msg"' in line and any(tag in line for tag in (b'"task_started"',b'"task_complete"',b'"turn_aborted"',b'"turn_failed"')) for line in lines):
                f.seek(max(0,size-4*1024*1024))
                data=f.read(4*1024*1024)
                # Only parse earlier lifecycle events. Never display historic tool payloads.
                earlier=data[:data.find(b"\n",max(0,len(data)-384*1024))+1]
                lines=[line for line in earlier.splitlines() if b'"event_msg"' in line and len(line)<131072]+lines
    except OSError: return status,updated,events,reply
    started=0
    for line in lines:
        try: entry=json.loads(line)
        except (ValueError,UnicodeError,RecursionError): continue
        if not isinstance(entry,dict):continue
        kind=entry.get("type")
        p=entry.get("payload")
        if not isinstance(p,dict):continue
        typ=p.get("type")
        at=stamp(entry.get("timestamp"))
        label=""
        if kind=="event_msg":
            if typ=="task_started":
                reply="";events=[];status="active";label=('Task started' if _en else "开始任务");started=at
            elif typ=="task_complete":
                status="done";label=('Task complete' if _en else "任务完成")
            elif typ=="turn_aborted":
                status="stopped";label=('Task interrupted' if _en else "任务中断")
            elif typ=="turn_failed":
                status="failed";label=('Task failed' if _en else "任务失败")
        elif kind=="response_item":
            if typ=="message" and p.get("role")=="assistant" and p.get("phase") in ("commentary","final_answer"):
                label=" ".join(str(c.get("text","")) for c in (p.get("content") or []) if isinstance(c,dict) and c.get("type")=="output_text")
                if p.get("phase")=="final_answer":status="done";reply=label[:8000];label=""
            elif typ in ("function_call","custom_tool_call"):
                label=('Calling · ' if _en else "调用工具 · ")+str(p.get("name") or ('Tool' if _en else "工具"))[:80]
            elif typ in ("function_call_output","custom_tool_call_output"):
                label=('Tool returned' if _en else "工具已返回")
        if label:
            updated=at or updated
            events.append(dict(at=at,text=" ".join(label.split())[:360]))
    if status=="active" and time.time()-(updated or started)>180:status="quiet"
    return status,updated,events[-8:][::-1],reply

import re,ast

def shell_record(payload):
    name=payload.get("name")
    typ=payload.get("type")
    if typ=="function_call" and name in ("exec_command","shell_command","shell","Bash"):
        try:a=json.loads(payload.get("arguments",""))
        except (ValueError,TypeError):return None
        if not isinstance(a,dict):return None
        cmd=a.get("cmd",a.get("command"))
        if isinstance(cmd,list) and all(isinstance(t,str) for t in cmd):
            cmd=cmd[-1] if len(cmd)>=3 and cmd[1] in ("-c","-lc") else " ".join(cmd)
        return cmd if isinstance(cmd,str) else None
    if typ=="custom_tool_call" and name=="exec":
        text=payload.get("input","")
        if not isinstance(text,str) or text.count("exec_command(")!=1:return None
        m=re.search(r"""\bexec_command\(\s*\{\s*["']?cmd["']?\s*:\s*([\x60'"])""",text)
        if not m:return None
        q=m[1];i=m.end()
        while i<len(text):
            if text[i]==q:break
            i+=2 if text[i]=="\\" else 1
        if i>=len(text) or not text[i+1:].lstrip().startswith((",", "}")):return None
        if q=="`":
            raw=text[m.end():i]
            return None if "${" in raw else raw
        try:return ast.literal_eval(text[m.end()-1:i+1])
        except (ValueError,SyntaxError):pass
    return None

def shell_history(row,home):
    path=Path(row["rollout_path"] or "").resolve()
    if not any(within(path,home/k) for k in ("sessions","archived_sessions")) or path.suffix!=".jsonl":return []
    try:
        with path.open("rb") as f:
            n=f.seek(0,2)
            f.seek(max(0,n-2097152))
            lines=f.read(2097152).splitlines()
    except OSError:return []
    calls={}
    for line in lines:
        try:
            item=json.loads(line)
            payload=item["payload"]
            typ=payload["type"]
            at=stamp(item.get("timestamp"))
            if item["type"]=="event_msg":
                obj=payload.get("item",payload)
                if obj.get("type") not in ("CommandExecution","exec_command_begin","exec_command_end"):continue
                key=obj.get("call_id") or obj.get("id")
                if not key:continue
                cmd=obj.get("command")
                if isinstance(cmd,list):cmd=cmd[-1] if len(cmd)>=3 and cmd[1] in ("-lc","-c") else " ".join(cmd)
                if not cmd and key in calls:cmd=calls[key]["cmd"]
                if not isinstance(cmd,str):continue
                out=obj.get("aggregated_output") or obj.get("stdout") or ""
                code=obj.get("exit_code")
                calls[key]=dict(id=str(key),cmd=cmd[:8192],output=str(out)[-16000:],code=code if type(code)==int else None,at=at)
                continue
            if item["type"]!="response_item":continue
            key=payload.get("call_id")
            if not isinstance(key,str):continue
            if typ in ("function_call","custom_tool_call"):
                cmd=shell_record(payload)
                if cmd:calls[key]=dict(id=key,cmd=cmd[:8192],output="",code=None,at=at)
            elif typ in ("function_call_output","custom_tool_call_output") and key in calls:
                out=payload.get("output","")
                if isinstance(out,list):out="\n".join(str(v.get("text","")) for v in out if isinstance(v,dict) and v.get("type") in ("output_text","input_text","text"))
                if not isinstance(out,str):continue
                try:body=json.loads(out)
                except ValueError:body=None
                if isinstance(body,dict) and isinstance(body.get("output"),str) and "exit_code" in body:
                    if type(body["exit_code"])==int:calls[key]["code"]=body["exit_code"]
                    out=body["output"]
                calls[key]["output"]=out[-16000:]
        except (ValueError,KeyError,TypeError,AttributeError,RecursionError):continue
    return list(calls.values())[-8:][::-1]

def scan(home,root,remote,selected=(),branches=()):
    root=str(uuid.UUID(root))
    home=home.resolve()
    db=home/"state_5.sqlite"
    scope=Path(request["workspace"]).resolve(strict=True) if remote else None
    with sqlite3.connect(db.as_uri()+"?mode=ro",uri=True,timeout=1) as c:
        c.row_factory=sqlite3.Row
        c.execute("pragma query_only=on")
        parent=c.execute("select cwd from threads where id=?",(root,)).fetchone()
        def allowed(row):
            return bool(row) and (not remote or within(Path(row["cwd"]).resolve(),scope))
        if not allowed(parent):raise ValueError(('Session not indexed or outside workspace' if _en else "会话未索引或不在允许的工作区"))
        result=[];seen={root};limited=False
        def descend(pid,depth):
            nonlocal limited
            ids=tuple(branches[:64]) if depth==1 else ()
            restrict=" and t.id in ("+",".join("?" for _ in ids)+")" if ids else ""
            children=c.execute("""select t.id,t.cwd,t.agent_nickname,t.agent_role,t.agent_path,t.model,t.updated_at,t.archived,
                t.rollout_path,substr(coalesce(nullif(t.name,''),t.title,''),1,160) as task,e.status as edge
                from thread_spawn_edges e join threads t on t.id=e.child_thread_id
                where e.parent_thread_id=?"""+restrict+" order by t.created_at desc,t.id limit 65",(pid,*ids)).fetchall()
            for r in children:
                if r["id"] in seen or not allowed(r):continue
                if len(result)>=64 or depth>12:limited=True;break
                seen.add(r["id"])
                state,updated,events,reply=summary(r,home)
                if state not in ("done","failed","stopped") and (r["archived"] or r["edge"]=="closed"):state="closed"
                result.append(dict(id=r["id"],parent=pid,depth=depth,name=r["agent_nickname"] or r["agent_path"] or r["id"][-8:],
                     role=r["agent_role"] or "",model=r["model"] or "",task=r["task"],state=state,updated=updated,events=events,reply=reply if r["id"] in selected else "",commands=shell_history(r,home) if r["id"] in selected else []))
                descend(r["id"],depth+1)
        descend(root,1)
        return dict(agents=result,truncated=limited)

if "request" in globals():
    try: print(json.dumps(scan(Path.home()/".codex",request["thread"],remoteMode,request.get("selected","").split(",")[:64],list(filter(None,request.get("branches","").split(","))))))
    except (ValueError,sqlite3.Error,OSError) as e: print(json.dumps(dict(error=('Could not read subagents · ' if _en else "读取子会话失败 · ")+str(e)[:140])))
