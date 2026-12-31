"""Single-request file and Git operations. Arguments are JSON on stdin, never shell text."""
_en = globals().get('perchEnglish', False)
import os,sys,stat,json,re,subprocess,time,hashlib
from pathlib import Path
BASE=Path(request["workspace"]) if globals().get("remoteMode") else None
SKIP={'.git','node_modules','.venv','.build','__pycache__','.next','.cache','vendor','target','dist','build','Pods','.idea','.gradle','DerivedData'}
def require(test,msg):
    if not test:raise ValueError(msg)
def confined(base,name):
    p=base/name
    require(not Path(name).is_absolute() and '..' not in Path(name).parts and '.git' not in Path(name).parts and p.resolve()==p,('Path outside workspace or symlink' if _en else '路径越界或包含符号链接'))
    return p
def search(root,q,content):
    rows=[];deadline=time.monotonic()+10
    for folder,dirs,files in os.walk(root):
        dirs[:]=sorted(n for n in dirs if n not in SKIP and not os.path.islink(os.path.join(folder,n)))
        for n in sorted(files):
            if len(rows)>=200 or time.monotonic()>deadline:return dict(hits=rows,truncated=True)
            p=Path(folder)/n
            try:
                st=p.lstat()
                if not stat.S_ISREG(st.st_mode):continue
                name=str(p.relative_to(root))
                if not content:
                    if q in name.casefold():rows.append(dict(path=name,number=0,line=''))
                elif q and st.st_size<=2097152:
                    data=p.read_bytes()
                    if b'\x00' in data:continue
                    for i,line in enumerate(data.decode('utf8').splitlines(),1):
                        if q in line.casefold():
                            rows.append(dict(path=name,number=i,line=line.strip()[:200]))
                            if len(rows)>=200:return dict(hits=rows,truncated=True)
            except (OSError,UnicodeError):pass
    return dict(hits=rows,truncated=False)
def run(a,remote):
    root=Path(a['root'])
    require(root.is_absolute() and root.resolve()==root and root.is_dir(),('Invalid directory' if _en else '目录无效'))
    require(not remote or root==BASE or BASE in root.parents,('Outside remote workspace' if _en else '超出远程工作区'))
    op=a['op'];name=a.get('path','')
    if op in ['find','grep']:return search(root,a['query'].casefold(),op=='grep')
    p=confined(root,name)
    if op in ['touch','mkdir','rename']:
        require(a['name'] not in ('','.','..','.git') and '/' not in a['name'] and '\0' not in a['name'],('Invalid filename' if _en else '文件名无效'))
        target=(p.parent if op=='rename' else p)/a['name']
        require(not os.path.lexists(target),('Destination exists' if _en else '目标已存在'))
        if op=='rename':
            require(p!=root and p.exists() and not p.is_symlink(),('Cannot rename' if _en else '无法重命名'))
            if sys.platform=='linux':
                import ctypes
                libc=ctypes.CDLL(None,use_errno=True)
                if libc.renameat2(-100,os.fsencode(p),-100,os.fsencode(target),1):raise OSError(ctypes.get_errno(),('Cannot overwrite destination' if _en else '不能覆盖目标'))
            else:
                import ctypes
                libc=ctypes.CDLL(None,use_errno=True)
                if libc.renamex_np(os.fsencode(p),os.fsencode(target),4):raise OSError(ctypes.get_errno(),('Cannot overwrite destination' if _en else '不能覆盖目标'))
        elif op=='touch':target.touch(exist_ok=False)
        else:target.mkdir()
        return dict(message=('Done' if _en else '完成'))
    if op=='editorDiff':
        require(p!=root, 'Invalid file')
        folder=p.parent
        while folder!=root and not os.path.lexists(folder/'.git'):
            folder=folder.parent
        root=folder
        name=str(p.relative_to(root))
    require((root/'.git').exists() and not (root/'.git').is_symlink(),('Repository not found' if _en else '没有找到仓库'))
    env=dict(os.environ,GIT_TERMINAL_PROMPT='0',GIT_PAGER='cat',GIT_SSH_COMMAND='ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ClearAllForwardings=yes')
    def git(*args,ok=(0,),data=None):
        proc=subprocess.run(['/usr/bin/git','--no-optional-locks','--literal-pathspecs','-C',str(root),'-c','core.fsmonitor=false','-c','color.ui=false',*args],input=data or b'',stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=env,timeout=35)
        if proc.returncode not in ok:
            raise ValueError(re.sub(r'(https?://)[^/\s]*@',r'\1',proc.stderr.decode('utf8','replace')[-800:]) or ('Git operation failed' if _en else 'Git 操作失败'))
        return proc.stdout
    require(git('rev-parse','--is-inside-work-tree','--show-prefix',ok=(0,128))==b'true\n\n',
            ('Repository not found. Refresh Git.' if _en else '仓库不可用，请刷新 Git。'))
    def snapshot():
        return hashlib.sha256(git('ls-files','-s','-z')+git('rev-parse','--verify','HEAD',ok=(0,128))+git('symbolic-ref','-q','HEAD',ok=(0,1))).hexdigest()
    def patch(cached):
        opts=['--cached'] if cached else []
        return git('diff','--no-ext-diff','--no-textconv','--no-renames',*opts,'--',name)
    if op=='inspect':
        rows=[]
        for line in git('status','--porcelain=v1','-z','--no-renames','-uall').decode().split('\0'):
            if line:rows.append(dict(code=line[:2],path=line[3:]))
        branches=git('for-each-ref','--format=%(refname:short)','refs/heads').decode().splitlines()
        head=git('symbolic-ref','--short','-q','HEAD',ok=(0,1)).decode().strip() or 'HEAD'
        return dict(changes=rows[:1000],branches=branches,branch=head,revision=snapshot(),truncated=len(rows)>1000)
    if op=='history':
        return dict(message=git('log','-30','--format=%h  %s  ·  %ar').decode('utf8','replace'))
    if op in ['diff','revert','hunk','stage','unstage']:
        require(bool(name),('No file selected' if _en else '未选择文件'))
    if op in ['diff','editorDiff','revert','hunk']:
        cached=a.get('cached')=='yes'
        raw=patch(cached)
        if not raw and not cached and p.is_file() and git('ls-files','--others','--exclude-standard','--',name):
            require(p.stat().st_size<=2097152,('File too large' if _en else '文件过大'))
            raw=git('diff','--no-index','--no-ext-diff','--no-textconv','--','/dev/null',name,ok=(0,1))
        if op=='editorDiff':
            staged=patch(True)
            sections=[('Staged' if _en else '已暂存', staged), ('Working tree' if _en else '工作区',raw)]
            content=b'\n'.join(title.encode()+b'\n'+body for title,body in sections if body)
            return dict(message=content[:350000].decode('utf8','replace'),truncated=len(content)>350000)
        rev=hashlib.sha256(raw).hexdigest()
        markers=list(re.finditer(b'(?m)^@@ ',raw))
        if op=='diff':return dict(message=raw[:350000].decode('utf8','replace'),revision=rev,truncated=len(raw)>350000,hunks=len(markers))
        require(a['revision']==rev and raw and not cached,('Diff changed. Refresh and try again.' if _en else '差异已变化，请刷新'))
        if op=='hunk':
            idx=int(a['hunk']);require(0<=idx<len(markers),('Invalid hunk' if _en else '片段无效'))
            part=raw[:markers[0].start()]+raw[markers[idx].start():markers[idx+1].start() if idx+1<len(markers) else None]
            git('apply','--reverse','--whitespace=nowarn','-',data=part)
        else:git('restore','--worktree','--',name)
    elif op=='stage':git('add','--',name)
    elif op=='unstage':git('reset','-q','--',name)
    elif op=='commit':
        require(a['revision']==snapshot(),('Staged changes changed. Refresh and review.' if _en else '暂存内容已变化，请刷新后核对'))
        require(bool(a['text'].strip()),('Empty commit message' if _en else '提交说明为空'))
        git('commit','-m',a['text'])
    elif op in ['switch','create']:
        branch=a['text'].strip()
        git('check-ref-format','--branch',branch)
        require(not branch.startswith('-') and not branch.startswith('@{'),('Invalid branch name' if _en else '分支名无效'))
        git('switch',*(['-c'] if op=='create' else ['--no-guess']),branch)
    elif op=='fetch':git('fetch','origin')
    elif op in ['pull','push']:
        branch=git('symbolic-ref','--short','HEAD').decode().strip()
        require(branch==a['branch'] and a['revision']==snapshot(),('Branch or staged changes changed' if _en else '当前分支或暂存内容已变化'))
        if op=='pull':git('pull','--ff-only','origin','refs/heads/'+branch)
        else:git('push','origin','HEAD:refs/heads/'+branch)
    else:raise ValueError(('Unsupported operation' if _en else '不支持此操作'))
    return dict(message=('Git operation complete' if _en else 'Git 操作完成'))
if __name__=='__main__':
    try:print(json.dumps(run(request,remoteMode)))
    except Exception as e:print(json.dumps(dict(error=str(e)[:1000])))
