# Publish Lunatic Decompiler on your GitHub

Target repository: https://github.com/Lunatic-FQWESQF/Lunatic-Decompiler

## Fastest setup: just the loadstring client

1. Open your repository and select **Add file → Upload files**.
2. Upload `Lunatic.luau` at the repository root (not inside an extra folder).
3. Commit the file to the **main** branch. The repository must be public for this URL to work without authentication.
4. Use:

```lua
local LunaUX = loadstring(game:HttpGet("https://raw.githubusercontent.com/Lunatic-FQWESQF/Lunatic-Decompiler/main/Lunatic.luau"))()
```

This URL will only work AFTER the file has been committed. The assistant prepared files but did not upload them to GitHub.

### Call it

```lua
-- Run the loader above first.
-- Supply an accessible LocalScript/ModuleScript you own, or raw bytecode.
local source = LunaUX.decompile(myScriptInstance, {
    typeAnnotations = true,
    transformCompoundAssignments = true,
})
print(source)
print(LunaUX.disassemble(myScriptInstance))
print(LunaUX.cfg(myScriptInstance)) -- graph JSON string, or error comment
```

`myScriptInstance` is an example variable: replace it with your own actual Instance.

The loader also installs `getgenv().LunaUX`, `getgenv().LunaticDecompiler`, `decompile`, and `disassemble` globals. The `LunaUX` variable represents the Lunatic client backed by the LunaUX engine; it does not embed the native engine in Luau.

To preserve existing `decompile` / `disassemble` globals:

```lua
getgenv().LunaticConfig = { InstallGlobals = false }
local LunaUX = loadstring(game:HttpGet("https://raw.githubusercontent.com/Lunatic-FQWESQF/Lunatic-Decompiler/main/Lunatic.luau"))()
```

## Important: GitHub is file hosting, not a decompiler server

GitHub Raw serves the Luau client. It cannot execute a Linux `.so`, Python server, or decompile API. GitHub Pages is also static hosting, so it cannot run this backend.

By default this client sends your bytecode to **https://lunaux-decompiler.dev** using the public API documented by LunaUX. You do NOT need your own domain, but you DO depend on LunaUX's service, limits, availability, and applicable terms. This is not an independent hosted engine. No API-key bypass is implemented. Do not send confidential bytecode without accepting that third-party processing.

The script itself adds no executor-name, PlaceId, or GameId telemetry headers. The remote service still receives normal network information and your bytecode. Responses can fail or be rate-limited. Earlier requests from this development environment received HTTP 403, so current third-party service success in your environment is not guaranteed.

### Use your own backend later (no custom domain required)

A hosting provider's HTTPS subdomain is enough. Deploy `server.py` plus the compatible engine/runtime to a Python/container host; configure authentication, TLS and abuse limits before exposing it publicly. The supplied development server has no authentication and is not production hardened.

```lua
getgenv().LunaticConfig = {
    Backend = "lunatic", -- POST /api/run, matches included Python server
    BaseURL = "https://YOUR-HOSTED-BACKEND-URL",
    InstallGlobals = true,
    CacheSize = 16,
}
local LunaUX = loadstring(game:HttpGet("https://raw.githubusercontent.com/Lunatic-FQWESQF/Lunatic-Decompiler/main/Lunatic.luau"))()
```

The URL above is a placeholder you must replace with your real backend, not a working deployment. Do not use localhost unless the HTTP runtime can actually reach the machine running the server.

For an alternative server that implements LunaUX's original `/api/decompile`, `/api/disassemble`, and `/api/cfg` routes, select `Backend = "lunaux"` with its URL instead.

## Requirements

This is for a compatible Luau environment providing `loadstring`, `game:HttpGet`, an HTTP `request` function, and `getscriptbytecode` when using script Instances. These are NOT all available in normal Roblox LocalScripts. The loader is not a standard Roblox Studio plugin and does not retrieve server-only scripts. You may pass already-obtained raw bytecode directly without `getscriptbytecode`.

Client features: built-in base64 encoding, bounded cache (16 entries by default, maximum 64), request spacing, clear error comments, configurable backend, optional global registration. HTTP timeouts are transport-dependent; this client does not claim to cancel hung executor requests. `clearCache()` releases cached request bytecode and results.

## Upload the full source

Extract the GitHub-ready archive, then upload the CONTENTS of its folder to the repository root. It includes the original local web workspace as well as the new client. `.gitignore` prevents committing runtimes and native binaries accidentally. The GitHub-ready archive intentionally excludes the separately published native engine binary; download it from the publisher for local server use (see README).

Retain upstream attribution and the license file under `licenses/`. Your new client and interface do not make the original LunaUX engine your own work. The repository license does not automatically establish separate binary redistribution permissions.

## Verification and trust

The new client passed 14 mocked transport/encoding/cache/error checks using a Lua runtime. These are NOT a Roblox/executor integration test, and the new client has not been tested against a successfully responding live LunaUX API. The local native engine previously passed 66/66 fixture operations.

For stable releases, consider replacing `main` in the loadstring URL with a full commit SHA that you verified after uploading. Loading mutable remote code executes whatever is currently at that URL; inspect it before running.
