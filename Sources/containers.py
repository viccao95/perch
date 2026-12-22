import os, subprocess, re, shutil, json, pathlib
_en = globals().get('perchEnglish', False)
os.environ["PATH"]="/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin:/Applications/Docker.app/Contents/Resources/bin"
for key in ("DOCKER_CONTEXT","DOCKER_HOST","DOCKER_TLS_VERIFY","DOCKER_CERT_PATH"):
    os.environ.pop(key,None)
docker=shutil.which("docker")
def call(args,cwd=None,timeout=14):
    if not docker: raise ValueError(('Docker CLI not found. Install Docker and start the engine.' if _en else "找不到 Docker CLI，请安装 Docker 并启动引擎"))
    r=subprocess.run([docker]+args,stdin=subprocess.DEVNULL,capture_output=True,cwd=cwd,timeout=timeout)
    if r.returncode: raise ValueError(r.stderr.decode(errors="replace").strip()[:500] or ('Docker command failed' if _en else "Docker 执行失败"))
    return r.stdout.decode(errors="replace")
def rows(args,fields):
    template="["+",".join("{{json "+f+"}}" for f in fields)+"]"
    return [json.loads(s) for s in call(args+["--format",template]).splitlines() if s]
def check(cond):
    if not cond: raise ValueError(('Docker target or project changed. Refresh and review.' if _en else "Docker 目标或项目配置已变更，请刷新并核对"))
def main():
    global host
    op=request["op"]
    host="unix:///var/run/docker.sock" if remoteMode else call(["context","inspect","--format","{{.Endpoints.docker.Host}}"]).strip()
    check(host.startswith("unix:///") and "\n" not in host)
    args=["--host",host]
    if op=="docker-list":
        fields=[".ID",".Names",".Image",".State",".Status",".Ports"]+['(.Label "com.docker.compose.'+key+'")' for key in ["project","project.working_dir","project.config_files"]]
        values=rows(args+["ps","-a","--no-trunc"],fields)
        return dict(endpoint=host,containers=[dict(zip("id name image state status ports project directory configs".split(),v)) for v in values])
    check(host==request["endpoint"])
    if op=="docker-stats":
        return dict(metrics={i:[cpu,mem,net] for i,cpu,mem,net in rows(args+["stats","--no-stream","--no-trunc"],[".ID",".CPUPerc",".MemUsage",".NetIO"])})
    ident=request["id"]
    check(re.fullmatch("[0-9a-f]{64}",ident))
    state=call(args+["inspect","--type","container","--format","{{.State.Status}}",ident]).strip()
    if op=="docker-deploy":
        labels=json.loads(call(args+["inspect","--type","container","--format","{{json .Config.Labels}}",ident]))
        project,directory,configs=[labels["com.docker.compose."+k] for k in ["project","project.working_dir","project.config_files"]]
        check([project,directory,configs]==[request[k] for k in ("project","directory","configs")])
        check(re.fullmatch("[a-z0-9][a-z0-9_-]*",project))
        base=pathlib.Path(directory).resolve(strict=True)
        allowed=pathlib.Path(request["workspace"] if remoteMode else request["root"]).resolve(strict=True)
        check(directory.startswith("/") and os.path.commonpath([str(allowed),str(base)])==str(allowed))
        compose=args+["compose","--project-directory",str(base),"-p",project]
        for name in configs.split(","):
            f=pathlib.Path(name).resolve(strict=True)
            check(name.startswith("/") and f.is_file() and f.suffix in (".yml",".yaml") and os.path.commonpath([str(base),str(f)])==str(base))
            compose+=["-f",str(f)]
        call(compose+["up","-d","--no-build","--pull","never","--force-recreate"],str(base),42)
    else:
        cmd=op.removeprefix("docker-") if hasattr(str,"removeprefix") else op[7:]
        check(op=="docker-"+cmd and state==request["state"] and state in {"start":["exited","created"],"stop":["running"],"restart":["running"],"rm":["exited","created","dead"]}.get(cmd,[]))
        call(args+[cmd,ident],timeout=38)
    return dict(message=('Done' if _en else "操作完成"))
try: print(json.dumps(main()))
except subprocess.TimeoutExpired: print(json.dumps(dict(error=('Docker timed out. Refresh to verify the current state.' if _en else "Docker 响应超时，请刷新确认实际状态"))))
except Exception as e: print(json.dumps(dict(error=str(e)[:500])))
