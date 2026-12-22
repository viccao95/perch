"""Local, opt-in Codex PreToolUse handler and noninteractive output relay."""
import fcntl, uuid, json, os, selectors, shlex, stat, subprocess, sys, tempfile, time

BASE = "/private/tmp/perch-live-" + str(os.getuid())
ME = os.path.realpath(__file__)

def hook(event):
    command = event.get("tool_input", {}).get("command")
    if (event.get("tool_name") != "Bash" or not isinstance(command, str)
            or not command or ME in command or len(command.encode()) > 60000
            or event["tool_input"].get("tty") or not os.path.isfile(BASE+"/enabled")):
        return {}
    try:
        info=os.lstat(BASE)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid!=os.getuid() or info.st_mode & 0o077:
            return {}
        with os.fdopen(os.open(BASE+"/listener.lock",os.O_RDONLY | os.O_NOFOLLOW), "rb") as f:
            if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
                return {}
            try:
                fcntl.flock(f,fcntl.LOCK_SH | fcntl.LOCK_NB)
            except BlockingIOError:
                pass
            else:
                return {}
    except OSError:
        return {}
    shell = os.environ.get("SHELL", "/bin/zsh")
    if shell not in ("/bin/bash", "/bin/zsh", "/bin/sh"):
        return {}
    args = ["/usr/bin/python3", "-I", ME, "run-hook", shell, str(event.get("session_id","")), command]
    return {"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow",
            "updatedInput":{"command":" ".join(map(shlex.quote,args))}}}

def relay(shell, session, cmd):
    if shell not in ("/bin/bash","/bin/sh","/bin/zsh"):
        raise ValueError("unknown shell")
    try:
        os.mkdir(BASE,0o700)
    except FileExistsError:
        pass
    except OSError:
        os.execl(shell,shell,"-c",cmd)
    info=os.lstat(BASE)
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        os.execl(shell,shell,"-c",cmd)
    pid=os.getpid()
    path=BASE+"/"+str(pid)+".json"
    start=time.time()
    buf=bytearray()
    def publish():
        data=dict(pid=pid,cmd=cmd,cwd=os.getcwd(),session=session,start=start,
                  output=buf.decode("utf-8","replace"))
        try:
            with tempfile.NamedTemporaryFile(dir=BASE,mode="w",delete=False) as f:
                json.dump(data,f,ensure_ascii=False)
            os.replace(f.name,path)
        except OSError:
            pass
    if os.isatty(1):
        os.execl(shell,shell,"-c",cmd)
    publish()
    try:
        p=subprocess.Popen([shell,"-c",cmd],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
        sel=selectors.DefaultSelector()
        sel.register(p.stdout,selectors.EVENT_READ,1)
        sel.register(p.stderr,selectors.EVENT_READ,2)
        dirty=False
        last=0
        while sel.get_map():
            for k,_ in sel.select(.08):
                chunk=os.read(k.fd,16384)
                if not chunk:
                    sel.unregister(k.fd)
                    continue
                buf.extend(chunk)
                del buf[:-65536]
                dirty=True
                while chunk:
                    chunk=chunk[os.write(k.data,chunk):]
            if dirty and time.monotonic()-last>.08:
                publish()
                last=time.monotonic()
                dirty=False
            if p.poll() is not None and not sel.select(0):
                break
        code=p.wait()
        return code if code>=0 else 128-code
    finally:
        try: os.unlink(path)
        except OSError: pass

if __name__=="__main__":
    if len(sys.argv)==5 and sys.argv[1] in ("run","run-hook"):
        # PreToolUse may report the parent session. The executing shell has the child ID.
        if sys.argv[1]=="run-hook":
            try:sys.argv[3]=str(uuid.UUID(os.environ.get("CODEX_THREAD_ID","")))
            except ValueError:pass
        sys.exit(relay(*sys.argv[2:]))
    print(json.dumps(hook(json.load(sys.stdin))))
