"""Read only the selected project directory and Git origin metadata."""
import base64, json, os, re, subprocess, sys
from urllib.parse import urlsplit, unquote, quote

def web(remote):
    if '://' not in remote:
        m=re.fullmatch(r'(?:[^@/:]+@)?([a-zA-Z0-9.-]+):(.+)',remote)
        if not m: return ''
        remote='ssh://'+m[1]+'/'+m[2]
    try:
        u=urlsplit(remote)
        host=u.hostname
        if u.scheme not in ('http','https','ssh','git') or not host or not re.fullmatch('[a-zA-Z0-9.-]+',host):return ''
        if u.scheme in ('http','https') and u.port:host+=':'+str(u.port)
        path=unquote(u.path).strip('/')
        if path.endswith('.git'):path=path[:-4]
        if len(path.split('/'))<2 or any(v in ('','.','..') for v in path.split('/')):return ''
        return ('http://' if u.scheme=='http' else 'https://')+host+'/'+quote(path,safe='/-_.')
    except ValueError:return ''

def git(path,*args):
    p=subprocess.run(['/usr/bin/git','--no-optional-locks','-C',path]+list(args),
        stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=4)
    return p.stdout.decode('utf-8','replace').strip() if not p.returncode else ''

def discover(path,details,scope):
    if not os.path.isabs(path) or not os.path.isdir(path): raise ValueError('directory unavailable')
    root=os.path.realpath(path)
    if root!=path or scope=="/" or os.path.commonpath([root,scope])!=scope:raise ValueError("invalid workspace")
    dirs=[root]+sorted(i.path for i in os.scandir(root) if i.is_dir(follow_symlinks=False) and not i.name.startswith('.'))
    if os.path.exists(os.path.join(root,'.git')):
        dirs=[root]
    elif root.startswith(scope+'/'):
        parent=os.path.dirname(root)
        while parent==scope or parent.startswith(scope+'/'):
            if os.path.exists(os.path.join(parent,'.git')):
                dirs=[parent]
                break
            parent=os.path.dirname(parent)
    results=[]
    for d in dirs:
        if not os.path.exists(os.path.join(d,'.git')):continue
        item=dict(path=d,web=web(git(d,'config','--get','remote.origin.url')),branch='',changes=[])
        if details:
            item['branch']=git(d,'symbolic-ref','--short','HEAD') or git(d,'rev-parse','--short','HEAD')
            p=subprocess.run(['/usr/bin/git','--no-optional-locks','-C',d,'-c','core.fsmonitor=false','-c','core.untrackedCache=false','-c','core.quotePath=false','status','--porcelain=v1','--no-renames','--ignore-submodules=all','-unormal'],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=6)
            item['changes']=p.stdout.decode('utf-8','replace').splitlines()[:200] if p.returncode==0 else ['无法读取 Git 状态']
        results.append(item)
        if len(results)>=40:break
    return results
if __name__=='__main__':
    path=base64.b64decode(sys.argv[1]).decode()
    print(json.dumps(discover(path,sys.argv[2]=='details',base64.b64decode(sys.argv[3]).decode())))
