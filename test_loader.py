"""Mocked transport checks, NOT an actual Roblox/executor integration test.
Optional development dependency: pip install lupa
"""
from pathlib import Path
from lupa import LuaRuntime
source = Path(__file__).with_name('Lunatic.luau').read_text()
def runtime(config='{}'):
    lua=LuaRuntime(unpack_returned_tuples=True)
    lua.execute('''
_G.LunaticConfig = CONFIG
function getgenv() return _G end
function typeof(v) return type(v) end
task = {wait=function() end}
local service = {}
function service:JSONEncode(t) capturedPayload=t; return t.bytecode .. (t.mode or '') end
function service:JSONDecode(t) return {ok=true, output='LOCAL SOURCE'} end
game = {GetService=function() return service end}
requests=0
function request(r)
 requests=requests+1; capturedRequest=r
 if failTransport then error('offline') end
 return {StatusCode=httpStatus or 200, Body=responseBody or 'REAL RESPONSE'}
end
'''.replace('CONFIG',config))
    client=lua.execute(source)
    return lua,client
count=0
for raw,expected in [('', ''),('f','Zg=='),('fo','Zm8='),('foo','Zm9v'),('foob','Zm9vYg=='),('fooba','Zm9vYmE='),('foobar','Zm9vYmFy')]:
    if not raw:continue
    l,c=runtime(); assert c.decompile(raw)=='REAL RESPONSE';assert l.globals().capturedPayload.bytecode==expected;count+=1
l,c=runtime();assert c.decompile('foo')=='REAL RESPONSE';assert c.decompile('foo')=='REAL RESPONSE';assert l.globals().requests==1;count+=1
c.clearCache();c.decompile('foo');assert l.globals().requests==2;count+=1
assert c.decompile('').startswith('-- Lunatic Decompiler Error:');count+=1
l.globals().httpStatus=429;assert 'HTTP 429' in c.decompile('another');count+=1
l.globals().httpStatus=200;l.globals().failTransport=True;assert 'offline' in c.decompile('other');l.globals().failTransport=False;assert c.decompile('other')=='REAL RESPONSE';count+=1
l,c=runtime('{InstallGlobals=false}');assert l.globals().decompile is None;count+=1
l,c=runtime('{Backend="lunatic", BaseURL="https://backend.example"}');assert c.decompile('foo')=='LOCAL SOURCE';assert l.globals().capturedRequest.Url=='https://backend.example/api/run';count+=1
l,c=runtime();assert c.cfg('foo')=='REAL RESPONSE';assert l.globals().capturedRequest.Headers['Content-Type']=='text/plain';assert l.globals().capturedRequest.Body=='Zm9v';count+=1
print(f'{count} mocked client checks passed (Lua runtime via lupa; not a Roblox test)')

# Exact source header cleanup, with CRLF preservation and arbitrary comments intact.
banner='-- [[ lunaux-decompiler.dev | v1.4.9 | discord.gg/2mJUD4XDDT ]]\r\n-- [[ Luau version 14 | Types version 3 | took 0.2ms ]]\r\n\r\n-- user comment\r\nprint("hello")'
l,c=runtime();l.globals().responseBody=banner
assert c.decompile('foo')=='-- user comment\r\nprint("hello")'
assert c.disassemble('foo')==banner
assert c.cfg('foo')==banner
l,c=runtime('{StripHeaders=false}');l.globals().responseBody=banner;assert c.decompile('foo')==banner
l,c=runtime();l.globals().responseBody='-- user comment\nprint(1)';assert c.decompile('foo')=='-- user comment\nprint(1)'
# Fake Roblox Instances model class inheritance; no engine or access bypass involved.
for kind in ('Script','LocalScript','ModuleScript'):
 l,c=runtime();l.execute('''
 function typeof(v) if type(v)=='table' and v.mockInstance then return 'Instance' end return type(v) end
 function getscriptbytecode(v) return 'bytecode' end
 sample={mockInstance=true, IsA=function(self,n) return n=='LuaSourceContainer' end}
 ''')
 assert c.decompile(l.globals().sample)=='REAL RESPONSE'
l.execute("function getscriptbytecode(v) error('not available') end")
assert 'Bytecode extraction failed' in c.decompile(l.globals().sample)
print('9 additional header/class/error checks passed; total 23 mocked checks')
