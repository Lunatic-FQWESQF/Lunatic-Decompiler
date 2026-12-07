import base64,json,concurrent.futures
from pathlib import Path
from server import run

def test(pair):
 p,mode=pair
 try:
  r=run({'bytecode':base64.b64encode(p.read_bytes()).decode(),'mode':mode})
  if not r.get('ok') or not r.get('output'): raise ValueError(r)
  if mode=='cfg': json.loads(r['output'])
  return {'sample':p.name,'mode':mode,'passed':True,'elapsed':r['elapsed']}
 except Exception as e:return {'sample':p.name,'mode':mode,'passed':False,'error':str(e)}
if __name__=='__main__':
 tasks=[(p,m) for p in Path(__file__).parent.joinpath('samples').glob('*.luauc') for m in ('decompile','disassemble','cfg')]
 with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex: results=list(ex.map(test,tasks))
 for bad in results:
  if not bad['passed']: print(bad)
 Path(__file__).parent.joinpath('test-results.json').write_text(json.dumps(results,indent=2))
 print(f"{sum(r['passed'] for r in results)}/{len(results)} passed")
 for payload in [{'bytecode':'??'}, {'bytecode':'AAAA'}, {'bytecode':'','mode':'shell'}]:
  try:run(payload);raise AssertionError('Invalid input accepted')
  except ValueError:pass
