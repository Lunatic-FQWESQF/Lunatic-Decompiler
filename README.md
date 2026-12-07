# Lunatic Decompiler

## GitHub loadstring client

Upload `Lunatic.luau` to the root of your `main` branch, then use:

```lua
local LunaUX = loadstring(game:HttpGet("https://raw.githubusercontent.com/Lunatic-FQWESQF/Lunatic-Decompiler/main/Lunatic.luau"))()
```

**This URL becomes available only after you upload the file.** GitHub hosts the client, not the engine. By default this client sends bytecode to LunaUX's third-party API. It can also target your own hosted Python backend. See [GITHUB-SETUP.md](GITHUB-SETUP.md) for requirements, examples, privacy, and setup.


A working local web workspace built around the published **LunaUX 1.4.9** native engine by boydev-1444. This is a new interface and orchestration layer, not a claim to have authored LunaUX's decompilation algorithms.

## Run in this workspace

```sh
cd /home/user/lunatic
python server.py
```

Open the live preview on port 8000. The server binds to 0.0.0.0 for this environment. It has no authentication: use a trusted local environment, not an unprotected public deployment.

1. Choose a fixture, upload raw `.luauc` / `.bin` bytecode, or paste base64.
2. Select Source, Disassembly, or Control flow.
3. Click Run. Each mode invokes the actual engine separately.
4. Copy or export the results. CFG export includes the full graph JSON.

The supplied fixtures are inputs, not precomputed outputs. Source reconstruction is performed fresh by the native engine.

## Implemented

- Real local decompilation, instruction disassembly, and control-flow extraction.
- `LunaUX` variable in `worker.py` instantiates the original local client.
- All 14 documented boolean engine options (upstream spellings preserved).
- Function/block CFG inspection, outgoing-edge details, and full JSON.
- Base64 and file input, drag and drop, sample selection, copy and export.
- Input validation, 2 MiB raw input limit, three concurrent workers, 25-second worker timeout.
- Separate subprocess per request: a native engine crash does not terminate the web server. This is process isolation, NOT an OS security sandbox or memory quota.
- Size, timing, input SHA-256, and meaningful errors.

## Verification

`python test_engine.py` passed **66/66** operations: 22 upstream bytecode fixtures × source/disassembly/CFG. CFG responses were also parsed as JSON. Malformed base64, unsupported headers and operations were rejected. This demonstrates successful execution on the included fixtures, not semantic correctness for every possible Luau program.

See `test-results.json` for per-fixture results.

## Runtime and downloading the project

The running workspace includes a standalone Linux x86-64 CPython 3.12 runtime under `runtime/python`. The downloadable source archive excludes that runtime to keep the package compact. It includes the native engine and source.

On another Linux x86-64 machine, create the required environment:

```sh
# Use an installed CPython 3.12 (not 3.13).
python3.12 -m venv runtime/python
runtime/python/bin/python3 -m pip install requests
python3 server.py
```

The server itself uses standard-library Python. The native worker needs CPython 3.12 and `requests`. The published binary imports requests even though the local client doesn't. The upstream client README says 3.13, but the downloaded engine referenced a 3.12 build and failed on both available 3.13 runtimes; CPython 3.12 works.

Do not install this Linux `.so` on Windows or ARM. Obtain a matching engine from the upstream download page and adapt the runtime/path if needed. Files in `engine/` retain original LunaUX attribution. The `client.py` file is copied unchanged from upstream `Scripts/Python/LocalAPI.py`.

## Repository exploration

Upstream inspected: https://github.com/boydev-1444/lunaux-decompiler

Commit: dfb734126da82529954b1169f5439af6fd686ee6

The public repository contains clients for Luau, Python, Rust, C++, C#, assets, and source/binary/decompiled test fixtures. It does **not** include the core native decompiler source. Therefore this project integrates the published engine, rather than pretending the entire engine can be rebuilt from the public repository.

Engine downloaded from: https://lunaux-decompiler.dev/download/lib/1.4.9/deb
Despite the `/deb` URL, the download is an ELF Python extension, not a Debian package. Remote API requests returned 403 in the initial environment check; the native library download succeeded, and the running project uses that local library rather than the HTTP decompile API.

## Limitations

- Raw Luau bytecode only, not Lua source, Roblox places/models, or an in-game executor.
- Original variable names/comments are not guaranteed recoverable from stripped bytecode.
- The upstream engine itself does not guarantee perfect reconstruction.
- No custom decompiler algorithm, source compiler, debugger, or bytecode execution is claimed here.
- No browser automation verification was performed; engine and HTTP endpoints were tested.
- Only inspect code you own or are authorized to analyze.

## Attribution and licensing

LunaUX by boydev-1444: https://github.com/boydev-1444/lunaux-decompiler

The upstream repository declares Apache-2.0. Its license is preserved under `licenses/LunaUX-APACHE-2.0.txt`, covering copied client and fixtures according to upstream terms. The native binary is downloaded separately from the publisher; check the publisher's binary distribution terms before redistributing it commercially. This project does not claim ownership of the upstream binary. Runtime dependencies retain their own licenses in the installed distribution.
