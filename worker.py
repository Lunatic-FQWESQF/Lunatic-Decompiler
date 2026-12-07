import sys,json,base64
from pathlib import Path
from engine.client import LunaUXClient
# Published LunaUX native engine; kept under its original name and attribution.
LunaUX = LunaUXClient(str(Path(__file__).parent/'engine/luna.so'))
def main():
    req=json.load(sys.stdin)
    data=base64.b64decode(req['bytecode'],validate=True)
    mode=req.get('mode','decompile')
    if mode not in ('decompile','disassemble','cfg'): raise ValueError('Unknown operation')
    result=LunaUX.decompile(data,req.get('options',{})) if mode=='decompile' else getattr(LunaUX,mode)(data)
    print(json.dumps({'ok':True,'output':result}))
if __name__=='__main__':
    try: main()
    except Exception as e: print(json.dumps({'ok':False,'error':str(e)}));sys.exit(1)
