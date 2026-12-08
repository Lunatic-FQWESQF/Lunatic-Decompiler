from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from output import clean_source_header
import hybrid
import json,subprocess,base64,time,hashlib,threading
ROOT=Path(__file__).resolve().parent
PYTHON=ROOT/'runtime/python/bin/python3'
LIMIT=2*1024*1024
slots=threading.BoundedSemaphore(3)
OPTIONS={'transformCompoundAssignments':True,'virtualizeContinues':True,'showFunctionInfo':True,'upvalueComments':True,'forNumericSugaring':False,'genericForSugaring':False,'collapseGuardClasuses':True,'expandWhileCondition':False,'inlineEmptyFunctions':True,'emitUtf':True,'useConst':False,'stringInterpolation':True,'typeAnnotations':False,'inlineTroughBlock':False}
def run(req):
    if req.get('mode','decompile') not in ('decompile','disassemble','cfg'): raise ValueError('Unsupported operation')
    b=base64.b64decode(req.get('bytecode',''),validate=True)
    if not b or len(b)>LIMIT: raise ValueError('Supply bytecode between 1 byte and 2 MiB')
    if b[0] == 100: raise ValueError('Experimental Luau class bytecode v100 is disabled in this build; native engine was not invoked.')
    if b[0] not in range(3,15): raise ValueError('Unsupported Luau bytecode version. Use raw .luauc/.bin, not source, model, or compressed data.')
    opts=req.get('options',{})
    if not isinstance(opts,dict) or any(k not in OPTIONS or type(v)!=bool for k,v in opts.items()): raise ValueError('Unknown option or non-boolean value')
    if req.get('mode','decompile')=='decompile':
        req=dict(req, options={'typeAnnotations':False,'useConst':False,'emitUtf':True,**opts})
    if not slots.acquire(blocking=False): raise ValueError('Engine busy. Please retry shortly.')
    start=time.perf_counter()
    try:
        provider=req.get('engine','lunaux')
        if provider not in ('lunaux','hybrid'): raise ValueError('Unknown engine')
        if provider=='hybrid' and req.get('mode','decompile')=='decompile':
            out=hybrid.decompile(b,req.get('options',{}),req.get('preference','lunaux'))
        else:
            p=subprocess.run([str(PYTHON),str(ROOT/'worker.py')],input=json.dumps(req),capture_output=True,text=True,timeout=25,cwd=ROOT)
            try: out=json.loads(p.stdout)
            except Exception: raise ValueError('Native engine failed safely in an isolated process (exit %s)'%p.returncode)
        if req.get('mode','decompile')=='decompile' and out.get('ok'):
            out['output']=clean_source_header(out['output'])
        out.update(elapsed=round((time.perf_counter()-start)*1000),size=len(b),sha256=hashlib.sha256(b).hexdigest())
        return out
    except subprocess.TimeoutExpired: raise ValueError('Engine exceeded the 25 second execution limit')
    finally: slots.release()
class Handler(BaseHTTPRequestHandler):
    def send(self,status,data,ctype='application/json'):
        body=json.dumps(data).encode() if ctype=='application/json' else data
        self.send_response(status);self.send_header('Content-Type',ctype);self.send_header('Content-Length',str(len(body)));self.send_header('X-Content-Type-Options','nosniff');self.end_headers();self.wfile.write(body)
    def do_GET(self):
        path=self.path.split('?')[0]
        if path=='/': return self.send(200,(ROOT/'index.html').read_bytes(),'text/html; charset=utf-8')
        if path=='/api/status': return self.send(200,{'engine':'LunaUX 1.4.9','backend':'local native · Python 3.12','ready':PYTHON.exists() and (ROOT/'engine/luna.so').exists(),'options':OPTIONS,'hybridReady':hybrid.available()})
        if path=='/api/samples': return self.send(200,[p.stem for p in sorted((ROOT/'samples').glob('*.luauc'))])
        if path.startswith('/api/sample/'):
            name=path.rsplit('/',1)[-1]
            if name not in [p.stem for p in (ROOT/'samples').glob('*.luauc')]: return self.send(404,{'error':'Sample not found'})
            return self.send(200,{'bytecode':base64.b64encode((ROOT/'samples'/f'{name}.luauc').read_bytes()).decode()})
        return self.send(404,{'error':'Not found'})
    def do_POST(self):
        if self.path!='/api/run': return self.send(404,{'error':'Not found'})
        try:
            n=int(self.headers.get('Content-Length',0))
            if n<=0 or n>3*LIMIT: raise ValueError('Invalid request size')
            req=json.loads(self.rfile.read(n))
            if not isinstance(req,dict): raise ValueError('Expected JSON object')
            out=run(req);self.send(200 if out['ok'] else 422,out)
        except Exception as e: self.send(400,{'ok':False,'error':str(e)})
if __name__=='__main__':
    print('Lunatic Decompiler • http://0.0.0.0:8000',flush=True)
    ThreadingHTTPServer(('0.0.0.0',8000),Handler).serve_forever()
