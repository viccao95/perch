"""Read-only token accounting. The same worker runs beside either transcript."""
import hashlib
import base64, functools, gzip, json, os, re, select, sqlite3, stat, sys
from pathlib import Path
from datetime import datetime

# Category projection preserves string offsets without a third-party regex runtime.
# Segmentation follows tiktoken's openai_public.py (see Assets/tiktoken-LICENSE.txt).
import unicodedata

class Categories(dict):
    def __missing__(self,code):
        ch = chr(code)
        cat = unicodedata.category(ch)
        value = {'Lu':'A','Lt':'A','Ll':'a','Lm':'~','Lo':'~'}.get(cat)
        if cat.startswith('M'):
            value = '^'
        if cat.startswith('N'):
            value = '0'
        self[code] = value or (ch if ch.isspace() else '.')
        return self[code]

CATEGORIES = Categories({i:chr(i) for i in range(128)})
CONTRACTION = r"(?i:'s|'t|'re|'ve|'m|'ll|'d)"
PATTERNS = {
    'o200k':re.compile(
        r"[^\r\nA-Za-z~0-9]?(?:[A-Z~^]*[a-z~^]+|[A-Z~^]+[a-z~^]*)"+CONTRACTION+
        r"?|[0-9]{1,3}| ?[^\sA-Za-z~0-9]+[\r\n/]*|\s*[\r\n]+|\s+(?!\S)|\s+"),
    'cl100k':re.compile(CONTRACTION+
        r"|[^\r\nA-Za-z~0-9]?[A-Za-z~]+|[0-9]{1,3}| ?[^\sA-Za-z~0-9]+[\r\n]*|\s+$|\s*[\r\n]|\s+(?!\S)|\s")
}
CATEGORIES.update({ord('~'):'.',ord('^'):'.'})

def model_id(model):
    return model if isinstance(model,str) and re.fullmatch(r'[A-Za-z0-9_./:-]{1,80}',model) else '—'

def encoding(model):
    m = model if isinstance(model,str) else ''
    if re.fullmatch(r'(gpt-4o|gpt-4\.1|gpt-4\.5|gpt-5(?:\.\d+)?|o1|o3|o4-mini)(-.*)?',m):
        return 'o200k',False
    if re.fullmatch(r'(gpt-4|gpt-3\.5(?:-turbo)?|gpt-35-turbo)(-.*)?',m):
        return 'cl100k',False
    return 'o200k',True

def counter(blob,name='o200k'):
    pattern = PATTERNS[name]
    data = gzip.decompress(blob)
    ranks = {}
    i = 0
    while i < len(data):
        end = i+1+data[i]
        ranks[data[i+1:end]] = len(ranks)
        i = end
    if len(ranks) != {'o200k':199998,'cl100k':100256}[name]:
        raise ValueError("Incomplete vocabulary")

    @functools.lru_cache(32768)
    def cost(piece):
        raw = piece.encode('utf8','replace')
        if raw in ranks:
            return 1
        parts = [raw[i:i+1] for i in range(len(raw))]
        def rank(i):
            return ranks.get(parts[i]+parts[i+1],200000)
        pairs = [rank(i) for i in range(len(parts)-1)]
        while pairs:
            best = min(pairs)
            if best == 200000:
                break
            j = pairs.index(best)
            parts[j] += parts.pop(j+1)
            pairs.pop(j)
            if j:
                pairs[j-1] = rank(j-1)
            if j < len(pairs):
                pairs[j] = rank(j)
        return len(parts)

    def count(text):
        return sum(cost(text[i:min(i+256,m.end())]) for m in pattern.finditer(text.translate(CATEGORIES))
                   for i in range(m.start(),m.end(),256))
    return count

def amount(obj):
    if isinstance(obj,dict):
        a,b = obj.get('input_tokens'),obj.get('output_tokens')
        if all(type(x) is int and 0 <= x < 10**15 for x in (a,b)):
            result = dict(input=a,output=b)
            cached = obj.get('cached_input_tokens')
            if type(cached) is int and 0 <= cached <= a:
                result['cached'] = cached
            return result

def fields(p):
    kind = p.get('type')
    if kind in ('message','agent_message'):
        return p.get('role') == 'assistant',p.get('content')
    if kind in ('function_call','custom_tool_call'):
        return True,[p.get('name'),p.get('input'),p.get('arguments')]
    if kind in ('function_call_output','custom_tool_call_output'):
        return False,p.get('output')
    if kind == 'additional_tools':
        return False,json.dumps(p.get('tools'),ensure_ascii=False,separators=(',',':'))
    return None,None

class Estimates:
    """Keep context lengths for each vocabulary. Only the model name selects one."""
    def __init__(self,counts,mode):
        self.counts = counts if isinstance(counts,dict) else {'o200k':counts}
        self.mode = mode
        self.base = dict.fromkeys(self.counts,0)
        self.context = self.base.copy()
        self.pending = {}
        self.model = None
        self.previous_input = None
        self.started = None
        self.reset_reason = 'first'
        self.partial = False

    def size(self,content):
        sizes = dict.fromkeys(self.counts,0)
        for v in content if isinstance(content,list) else [content]:
            text = v.get('text') if isinstance(v,dict) else v
            if isinstance(text,str):
                for name,count in self.counts.items():
                    sizes[name] += count(text)
            elif v is not None:
                self.partial = True
        return sizes

    def prefix(self,key,name):
        # Explain only the opening request of each turn in the UI.
        if self.started is None or key == '—':
            return None,'unknown',None
        if not self.previous_input:
            return 0,self.reset_reason,None
        model,vocab,stamp,length = self.previous_input
        gap = int(self.started-stamp) if stamp is not None and self.started>=stamp else None
        if (key,name) != (model,vocab):
            return 0,'model',gap
        if gap is None:
            return 0,'unknown',None
        version = re.match(r'gpt-(\d+)(?:\.(\d+))?',key)
        v = (int(version[1]),int(version[2] or 0)) if version else (0,0)
        # The 30-minute minimum is not an eviction deadline. Use an
        # optimistic reuse window for models supporting the longer lifetime.
        window = 12*3600 if v >= (5,6) else 1800 if v == (5,5) else 300
        if gap >= window:
            return 0,'expired',gap
        length = min(length,self.pending[name]['input'])
        if length < 1024:
            return 0,'short',gap
        block = 1 if v >= (5,6) else 2048 if v == (5,5) else 128
        return length//block*block,'reuse',gap

    def replace(self,p):
        self.reset_reason = 'compact'
        self.previous_input = None
        self.context = self.base.copy()
        items = p.get('replacement_history')
        parts = (fields(x)[1] for x in items) if items else [p.get('message')]
        for part in parts:
            for name,n in self.size(part).items():
                self.context[name] += n

    def apply(self,row,model=None):
        if not self.pending:
            return
        name,fallback = encoding(model or self.model)
        if self.mode in self.counts:
            name,fallback = self.mode,False
        if name not in self.counts:
            name,fallback = next(iter(self.counts)),True
        if fallback:
            row['fallback'] = True
        row['encodings'] = sorted(set(row.get('encodings',[])) | {name})
        key = model_id(model or self.model)
        by_model = row.get('perchModels',{}).copy()
        by_model[key] = by_model.get(key,0)+sum(self.pending[name].values())
        row['perchModels'] = by_model
        old = row.get('perch') or dict(input=0,output=0,cached=0)
        row['perch'] = {k:old[k]+n for k,n in self.pending[name].items()}
        cached,reason,gap = self.prefix(key,name)
        if 'cacheReason' not in row:
            row['cacheReason'] = reason
            if gap is not None:
                row['gapSeconds'] = gap
        if cached is not None and 'cached' in old:
            row['perch']['cached'] = old['cached'] + cached
        return key,name,self.started,self.pending[name]['input']

    def finish(self,row,model=None):
        if self.pending:
            self.previous_input = self.apply(row,model)
            self.pending = {}

    def item(self,row,p,stamp):
        output,content = fields(p)
        if output is None:
            return
        if not output:
            self.finish(row)
        elif not self.pending:
            self.started = stamp
        for name,n in self.size(content).items():
            if output and row is not None:
                entry = self.pending.setdefault(name,dict(input=self.context[name],output=0))
                entry['output'] += n
            self.context[name] += n

class Ledger:
    def __init__(self,count,mode='auto'):
        self.estimate = Estimates(count,mode)
        self.rows = {}
        self.turn = None
        self.official = self.previous = None
        self.partial = False
        self.direct = set()
        self.responses = set()

    def row(self,key):
        return self.rows.setdefault(key,dict(id=key,codex=None,perch=None))

    def add(self,kind,p,stamp=None):
        t = p.get('type')
        key = p.get('turn_id')
        if not isinstance(key,str) or not re.fullmatch('[a-zA-Z0-9_-]{1,100}',key):
            key = None
        estimate = self.estimate
        current = self.rows.get(self.turn)
        start = kind == 'event_msg' and (t == 'task_started' or
            (t == 'item_completed' and (p.get('item') or {}).get('type') == 'UserMessage' and key != self.turn))
        if start or (kind == 'turn_context' and key and key != self.turn):
            estimate.finish(current)
            self.turn = key
            estimate.model = p.get('model')
            if key:
                self.row(key)
        elif kind == 'turn_context':
            estimate.model = p.get('model')
        elif kind == 'token_usage_record':
            response = p.get('response_id')
            usage = amount(p.get('usage'))
            if isinstance(response,str) and response:
                response = hashlib.sha256(response.encode()).hexdigest()
                if response in self.responses:
                    return
                self.responses.add(response)
            if key == self.turn and current is not None:
                estimate.finish(current,p.get('model'))
            if key and usage and isinstance(response,str) and response:
                model = model_id(p.get('model'))
                models = self.row(key).setdefault('models',{})
                models[model] = models.get(model,0)+usage['input']+usage['output']
            if key and amount(p.get('turn_token_usage')):
                self.direct.add(key)
                self.row(key)['codex'] = amount(p['turn_token_usage'])
            self.official = amount(p.get('thread_token_usage')) or self.official
        elif kind == 'event_msg' and t == 'token_count':
            total = amount((p.get('info') or {}).get('total_token_usage'))
            keys = ('input','output')
            if not total or (self.previous and all(total[k] == self.previous[k] for k in keys)):
                return
            old = self.previous or dict(input=0,output=0,cached=0)
            self.previous = total
            if any(total[k] < old[k] for k in keys):
                self.partial = True
                return
            key = key or self.turn
            if key not in self.direct or not self.official:
                self.official = total
            if key and key not in self.direct:
                row = self.row(key)
                prior = row['codex'] or dict(input=0,output=0,cached=0)
                row['codex'] = {k:prior[k]+total[k]-old[k] for k in keys}
                if all('cached' in value for value in (prior,old,total)):
                    diff = total['cached']-old['cached']
                    if 0 <= diff <= total['input']-old['input']:
                        row['codex']['cached'] = prior['cached']+diff
        elif kind == 'session_meta':
            estimate.reset_reason = 'first'
            estimate.previous_input = None
            estimate.base = estimate.size(p.get('base_instructions'))
            estimate.context = estimate.base.copy()
        elif kind == 'compacted':
            estimate.finish(current)
            estimate.replace(p)
        elif kind == 'response_item':
            estimate.item(current,p,stamp)

    def report(self):
        rows = [row.copy() for row in self.rows.values()]
        if self.estimate.pending:
            self.estimate.apply(next(r for r in rows if r['id']==self.turn))
        parts = [r['perch'] for r in rows if r['perch']]
        total = {k:sum(a[k] for a in parts) for k in ('input','output')} if parts else None
        if total and all('cached' in a for a in parts):
            total['cached'] = sum(a['cached'] for a in parts)
        return dict(turns=rows,codex=self.official,perch=total,partial=self.partial or self.estimate.partial)

def transcript(home,session,root):
    if root:
        with sqlite3.connect((home/'state_5.sqlite').as_uri()+'?mode=ro',uri=True,timeout=1) as db:
            path,cwd = db.execute('SELECT rollout_path,cwd FROM threads WHERE id=? AND archived=0',(session,)).fetchone()
        Path(cwd).resolve().relative_to(Path(root).resolve())
    else:
        path = session
    path = Path(path).resolve(strict=True)
    path.relative_to((home/'sessions').resolve(strict=True))
    if path.suffix != '.jsonl':
        raise ValueError()
    return path

# Only counts, de-duplication keys and bounded file fingerprints cross the pipe.
def boundary(f,pos):
    f.seek(0)
    head = f.read(min(pos,4096))
    f.seek(max(0,pos-4096))
    return hashlib.sha256(head+f.read(min(pos,4096))).hexdigest()

def checkpoint(ledger,f,st,pos):
    e = ledger.estimate
    return dict(file=[st.st_dev,st.st_ino],pos=pos,stamp=st.st_mtime_ns,edge=boundary(f,pos),
                mode=e.mode,rows=ledger.rows,turn=ledger.turn,official=ledger.official,
                previous=ledger.previous,partial=ledger.partial,direct=list(ledger.direct),
                responses=list(ledger.responses),model=model_id(e.model) if e.model else None,
                base=e.base,context=e.context,pending=e.pending,prior=e.previous_input,
                started=e.started,reason=e.reset_reason,incomplete=e.partial)

def resume(ledger,f,st,c):
    e = ledger.estimate
    if not c or c['file']!=[st.st_dev,st.st_ino] or c['mode']!=e.mode or c['base'].keys()!=e.base.keys():
        return 0
    pos = c['pos']
    if not 0<pos<=st.st_size or (pos==st.st_size and c['stamp']!=st.st_mtime_ns) or boundary(f,pos)!=c['edge']:
        return 0
    ledger.rows,ledger.turn,ledger.official = c['rows'],c['turn'],c['official']
    ledger.previous,ledger.partial = c['previous'],c['partial']
    ledger.direct,ledger.responses = set(c['direct']),set(c['responses'])
    e.model,e.base,e.context,e.pending = c['model'],c['base'],c['context'],c['pending']
    e.previous_input,e.started,e.reset_reason,e.partial = c['prior'],c['started'],c['reason'],c['incomplete']
    return pos

# Strip only literal image fields, never quoted JSON inside messages or tool results.
# Decoding multi-MB ASCII images alongside Unicode text widens the whole JSON string.
_IMAGE = re.compile(rb'"type"\s*:\s*"input_image"\s*,\s*"image_url"\s*:\s*"data:image/[\w.+-]+;base64,[A-Za-z0-9+/=]+"')

def token_record(line):
    if len(line) >= 262144 and b'"image_url"' in line:
        line = _IMAGE.sub(b'"type":"input_image","image_url":""',line)
    return json.loads(line)

def watch(path,count,once=False,mode='auto',saved=False):
    identity = pos = None
    caching = saved is not False
    while True:
        with os.fdopen(os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK),'rb') as f:
            st = os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
                raise ValueError()
            reset = identity != (st.st_dev,st.st_ino) or st.st_size < pos
            if reset:
                identity = (st.st_dev,st.st_ino)
                ledger = Ledger(count,mode)
                pos = resume(ledger,f,st,saved)
                saved = None
            f.seek(pos)
            changed = reset
            while f.tell() < st.st_size:
                line = f.readline(16*1024*1024)
                if not line.endswith(b'\n'):
                    if len(line)<16*1024*1024:
                        break
                    ledger.partial = True
                    while line and not line.endswith(b'\n'):
                        line = f.readline(1024*1024)
                    pos = f.tell()
                    continue
                pos = f.tell()
                try:
                    o = token_record(line)
                    stamp = None
                    if o['type'] in ('event_msg','response_item') and isinstance(o.get('timestamp'),str):
                        try:
                            stamp = datetime.fromisoformat(o['timestamp'].replace('Z','+00:00')).timestamp()
                        except (ValueError,OverflowError,OSError):
                            pass
                    ledger.add(o['type'],o['payload'],stamp)
                    del o,line
                    changed = True
                except (TypeError,KeyError,ValueError,AttributeError,RecursionError):
                    ledger.partial = True
            if changed:
                if caching:
                    state = json.dumps(checkpoint(ledger,f,st,pos),separators=(',',':'))
                    if len(state)<=2*1024*1024:
                        print('@'+state)
                print(json.dumps(ledger.report(),separators=(',',':')),flush=True)
        if once or select.select([sys.stdin],[],[],0.8)[0]:
            return

if __name__ == '__main__':
    session,root,*options = json.loads(base64.b64decode(sys.argv[1]))
    path = transcript(Path.home()/'.codex',session,root)
    blob = sys.stdin.buffer.read(int(sys.argv[2]))
    split,mode = options[:2] or (len(blob),'auto')
    saved = False
    if len(options)>2:
        size = options[2]
        saved = json.loads(sys.stdin.buffer.read(size)) if size else None
    # Reattaching or receiving official-only updates needs no decompression.
    def lazy_counter(data,name):
        count = None
        def size(text):
            nonlocal count
            if count is None:
                count = counter(data,name)
            return count(text)
        return size
    counts = {'o200k':lazy_counter(blob[:split],'o200k')}
    if split < len(blob):
        counts['cl100k'] = lazy_counter(blob[split:],'cl100k')
    watch(path,counts,len(sys.argv)>3,mode,saved)
