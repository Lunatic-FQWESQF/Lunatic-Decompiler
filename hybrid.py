"""Two isolated local engines. Select whole outputs using syntax checks, NOT semantic claims."""
from pathlib import Path
import os,json,subprocess,tempfile,base64,concurrent.futures,time
ROOT=Path(__file__).resolve().parent
LUACID=Path(os.environ.get('LUACID_BINARY',str(ROOT/'engine/luau-decompiler')))
COMPILER=Path(os.environ.get('LUAU_COMPILER',str(ROOT/'engine/luau-compile')))

def available():return LUACID.is_file() and COMPILER.is_file()
def validate(text,folder,name):
    p=folder/(name+'.luau');p.write_text(text)
    try:
        r=subprocess.run([str(COMPILER),'--only-parse',str(p)],capture_output=True,text=True,timeout=8)
        return r.returncode==0,r.stderr[:2000].replace(str(folder),'<temporary>')
    except Exception as e:return False,str(e)
def candidate(engine,data,options,folder):
    started=time.perf_counter()
    result={'engine':engine,'ok':False,'syntaxValidated':False,'semanticValidated':False}
    try:
        if engine=='lunaux':
            p=subprocess.run([str(ROOT/'runtime/python/bin/python3'),str(ROOT/'worker.py')],input=json.dumps({'mode':'decompile','bytecode':base64.b64encode(data).decode(),'options':options}),capture_output=True,text=True,timeout=25)
            try:r=json.loads(p.stdout)
            except Exception:raise ValueError('Native worker exited without JSON (exit %s)'%p.returncode)
            if not r.get('ok'):raise ValueError(r.get('error','Native engine failed'))
            text=r['output']
        else:
            path=folder/'input.luauc';path.write_bytes(data)
            p=subprocess.run([str(LUACID),str(path)],capture_output=True,text=True,timeout=25)
            if p.returncode:raise ValueError(p.stderr[:2000] or 'CLI failed')
            text=p.stdout
        if not text.strip():raise ValueError('Empty source output')
        result.update(ok=True,output=text)
        valid,detail=validate(text,folder,engine)
        result.update(syntaxValidated=valid)
        if not valid:result['validationError']=detail
    except Exception as e:result['error']=str(e)
    result['elapsed']=round((time.perf_counter()-started)*1000)
    return result

def decompile(data,options=None,preference='lunaux'):
    if not available():raise ValueError('Hybrid engines not installed: need engine/luau-decompiler and engine/luau-compile')
    if preference not in ('lunaux','luacid'):raise ValueError('Invalid hybrid preference')
    with tempfile.TemporaryDirectory(prefix='lunatic-hybrid-') as d:
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
            futures=[ex.submit(candidate,e,data,options or {},Path(d)) for e in ('lunaux','luacid')]
            candidates=[f.result() for f in futures]
    # Avoid "quality scores" based on source length, names, or attractive layout.
    valid=[c for c in candidates if c.get('ok') and c.get('syntaxValidated')]
    picked=next((c for c in valid if c['engine']==preference),valid[0] if valid else None)
    report={'candidates':candidates,'selectionPolicy':'Syntax-valid whole output; configured preference breaks ties. No semantic ranking or code splicing.','semanticValidated':False}
    if not picked:return dict(report,ok=False,error='Neither engine produced source accepted by the official Luau parser')
    return dict(report,ok=True,output=picked['output'],selectedEngine=picked['engine'],syntaxValidated=True)
