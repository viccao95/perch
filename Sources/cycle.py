"""Aggregate recorded requests for one user, account and half-open quota window."""
from datetime import datetime
import json, os, sqlite3, stat, sys
from pathlib import Path

def summarize(home,account,user,start,end):
    if not account or not user or end <= start:
        raise ValueError()
    result = dict(input=0, output=0, cached=0, models={}, partial=False)
    seen = set()
    folders = [(home/name).resolve() for name in ('sessions','archived_sessions')]
    with sqlite3.connect((home/'state_5.sqlite').as_uri()+'?mode=ro',uri=True,timeout=1) as db:
        paths = db.execute('SELECT DISTINCT rollout_path FROM threads WHERE creator_account_id=? AND creator_user_id=?',
                           (account,user)).fetchall()
    for (raw,) in paths:
        try:
            path = Path(raw).resolve(strict=True)
            if path.suffix != '.jsonl' or not any(folder in path.parents for folder in folders):
                result['partial'] = True
                continue
            with os.fdopen(os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK),'rb') as f:
                st = os.fstat(f.fileno())
                if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or st.st_mtime < start:
                    continue
                for line in f:
                    if b'"token_usage_record"' not in line:
                        continue
                    try:
                        obj = json.loads(line)
                        if obj['type'] != 'token_usage_record':
                            continue
                        stamp = datetime.fromisoformat(obj['timestamp'].replace('Z','+00:00'))
                        if stamp.tzinfo is None or not start <= stamp.timestamp() < end:
                            continue
                        p = obj['payload']
                        key = p['response_id']
                        if not isinstance(key,str) or not key or key in seen:
                            continue
                        usage = p['usage']
                        a,b = usage['input_tokens'],usage['output_tokens']
                        if any(type(x) != int or not 0 <= x < 10**15 for x in (a,b)):
                            result['partial'] = True
                            continue
                        seen.add(key)
                        result['input'] += a
                        result['output'] += b
                        cached = usage.get('cached_input_tokens')
                        if type(cached) is not int or not 0 <= cached <= a:
                            result['cached'] = None
                        elif result['cached'] is not None:
                            result['cached'] += cached
                        model = p.get('model') or '—'
                        if not isinstance(model,str) or len(model)>80 or not model.isprintable():
                            model = '—'
                        result['models'][model] = result['models'].get(model,0)+a+b
                    except (TypeError,KeyError,ValueError,AttributeError,RecursionError):
                        result['partial'] = True
        except (OSError,TypeError,ValueError):
            result['partial'] = True
    return result

if __name__ == '__main__':
    print(json.dumps(summarize(Path.home()/'.codex',**json.load(sys.stdin))))
