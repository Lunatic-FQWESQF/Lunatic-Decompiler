-- Lunatic Decompiler: GitHub-hosted Luau client.
-- Decompilation algorithms provided by LunaUX (boydev-1444).
-- This file is a client, NOT an offline Luau decompiler.
-- Default: bytecode is sent to https://lunaux-decompiler.dev.
-- No executor identifiers, game IDs, or telemetry headers are added.
-- Use only on scripts you own or have permission to inspect.
local env = (type(getgenv) == "function" and getgenv()) or _G
local config = env.LunaticConfig or {}
local HttpService = game:GetService("HttpService")
local backend = config.Backend or "lunaux"
assert(backend == "lunaux" or backend == "lunatic", "Backend must be lunaux or lunatic")
local base = config.BaseURL or (backend == "lunaux" and "https://lunaux-decompiler.dev" or "")
base = base:gsub("/+$", "")
assert(base:match("^https?://"), "Set LunaticConfig.BaseURL to your backend URL")
local requestFn = request or http_request or (syn and syn.request) or (fluxus and fluxus.request) or (krnl and krnl.request)
assert(type(requestFn) == "function", "Lunatic requires an environment with an HTTP request function")

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function encode64(data)
    local out = {}
    for i = 1, #data, 3 do
        local a, b, c = data:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        out[#out + 1] = alphabet:sub(math.floor(n / 262144) % 64 + 1, math.floor(n / 262144) % 64 + 1)
        out[#out + 1] = alphabet:sub(math.floor(n / 4096) % 64 + 1, math.floor(n / 4096) % 64 + 1)
        out[#out + 1] = b and alphabet:sub(math.floor(n / 64) % 64 + 1, math.floor(n / 64) % 64 + 1) or "="
        out[#out + 1] = c and alphabet:sub(n % 64 + 1, n % 64 + 1) or "="
    end
    return table.concat(out)
end
local function rawBytecode(source)
    if type(source) == "string" then return source end
    assert(typeof(source) == "Instance", "Expected a script Instance or raw bytecode string")
    -- Covers LocalScript, ModuleScript, and Script, including RunContext.Client.
    -- Class eligibility does not imply bytecode is replicated or accessible.
    assert(source:IsA("LuaSourceContainer"), "Expected a LuaSourceContainer (Script, LocalScript, or ModuleScript)")
    assert(type(getscriptbytecode) == "function", "getscriptbytecode is unavailable")
    local ok, bytecode = pcall(getscriptbytecode, source)
    assert(ok, "Bytecode extraction failed; the script may be server-only or inaccessible: " .. tostring(bytecode))
    assert(type(bytecode) == "string" and #bytecode > 0, "No accessible bytecode returned; server-only code cannot be recovered from a client")
    return bytecode
end
local function errorComment(message)
    return "-- Lunatic Decompiler Error: " .. tostring(message):gsub("[\r\n]", " ")
end
local LunaUX = {
    Name = "Lunatic Decompiler",
    Version = "1.4.0",
    Backend = backend,
    BaseURL = base,
    Engine = "LunaUX",
}
-- Bounded cache. Entries are exact requests, including options and mode.
local cache, order = {}, {}
local cacheSize = math.max(0, math.min(tonumber(config.CacheSize) or 16, 64))
local running = false
local lastRequest = -math.huge
local function perform(mode, source, options)
    local data = rawBytecode(source)
    assert(type(data) == "string" and #data > 0, "Empty or invalid bytecode")
    assert(#data <= 2 * 1024 * 1024, "Bytecode exceeds 2 MiB")
    if options ~= nil then
        assert(type(options) == "table", "Options must be a table")
        for key, value in pairs(options) do
            assert(type(key) == "string" and type(value) == "boolean", "Options must contain string keys and boolean values")
        end
    end
    local encoded = encode64(data)
    local payload = {bytecode = encoded}
    local url = base .. "/api/" .. mode
    local contentType = "application/json"
    local body
    if backend == "lunatic" then
        payload.mode = mode
        if options and next(options) then payload.options = options end
        url = base .. "/api/run"
        body = HttpService:JSONEncode(payload)
    elseif mode == "cfg" then
        contentType = "text/plain"
        body = encoded
    else
        if options and next(options) then payload.options = options end
        body = HttpService:JSONEncode(payload)
    end
    local cacheKey = url .. "\n" .. body
    if cache[cacheKey] then return cache[cacheKey] end
    assert(not running, "A request is already running; try again after it completes")
    running = true
    -- Always clear the lock, including when the transport throws an exception.
    local success, result = pcall(function()
        local waitTime = 0.5 - (os.clock() - lastRequest)
        if waitTime > 0 then task.wait(waitTime) end
        lastRequest = os.clock()
        local response = requestFn({Url = url, Method = "POST", Headers = {["Content-Type"] = contentType}, Body = body})
        assert(type(response) == "table", "HTTP transport returned no response")
        local status = tonumber(response.StatusCode or response.Status) or 0
        local text = response.Body or ""
        if status < 200 or status >= 300 then
            error("HTTP " .. status .. ": " .. text:sub(1, 600), 0)
        end
        if backend == "lunatic" then
            local parsed = HttpService:JSONDecode(text)
            assert(parsed.ok and type(parsed.output) == "string", parsed.error or "Invalid backend response")
            return parsed.output
        end
        -- The upstream Python HTTP client returns response text verbatim.
        return text
    end)
    running = false
    if not success then error(result, 0) end
    if cacheSize > 0 then
        cache[cacheKey] = result
        order[#order + 1] = cacheKey
        if #order > cacheSize then cache[table.remove(order, 1)] = nil end
    end
    return result
end
-- Presentation-only cleanup. Never strip licenses or arbitrary source comments.
-- CFG JSON and disassembly remain unchanged. Retain upstream credit in this file.
local function cleanSourceHeader(text)
    if config.StripHeaders == false then return text end
    local removed = false
    for _ = 1, 2 do
        local line, rest = text:match("^([^\n]*)\n(.*)$")
        if not line then break end
        line = line:gsub("\r$", "")
        local banner = line:match("^%-%- %[%[ lunaux%-decompiler%.dev |.* %]%]$")
        local metadata = line:match("^%-%- %[%[ Luau version %d+ | Types version %d+ | took .* %]%]$")
        if not banner and not metadata then break end
        text = rest
        removed = true
    end
    if removed then text = text:gsub("^\r?\n", "", 1) end
    return text
end
local function call(mode, source, options)
    local ok, result = pcall(perform, mode, source, options)
    if not ok then return errorComment(result) end
    return mode == "decompile" and cleanSourceHeader(result) or result
end
-- Original Lunatic inspection helpers; no Oracle/Roblox source is embedded.
-- Hide comments and string literals before heuristic token inspection. This is
-- not a Luau parser. Interpolated strings are opaque (expressions are not checked).
local function maskNonCode(text)
    local out, i, n = {}, 1, #text
    local function longEnd(pos)
        local equals = text:match("^%[(=*)%[", pos)
        if equals == nil then return nil end
        local close = "]" .. equals .. "]"
        local _, finish = text:find(close, pos + #equals + 2, true)
        return finish or n
    end
    local function hide(a, b)
        -- Preserve newline layout for meaningful line numbers.
        out[#out + 1] = text:sub(a, b):gsub("[^\r\n]", " ")
    end
    while i <= n do
        local c = text:sub(i, i)
        if text:sub(i, i + 1) == "--" then
            local finish = longEnd(i + 2)
            if not finish then finish = (text:find("\n", i + 2, true) or (n + 1)) - 1 end
            hide(i, finish)
            i = finish + 1
        elseif c == '"' or c == "'" or c == "`" then
            local finish = i + 1
            while finish <= n do
                local at = text:sub(finish, finish)
                if at == "\\" then finish = finish + 2
                elseif at == c then break
                else finish = finish + 1 end
            end
            finish = math.min(finish, n)
            hide(i, finish)
            i = finish + 1
        elseif c == "[" and longEnd(i) then
            local finish = longEnd(i)
            hide(i, finish)
            i = finish + 1
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end
function LunaUX.diagnose(sourceText)
    assert(type(sourceText) == "string", "diagnose expects decompiled source text")
    local warnings = {}
    local masked = maskNonCode(sourceText)
    local function warnAt(code, message, offset)
        local _, lines = masked:sub(1, offset - 1):gsub("\n", "\n")
        warnings[#warnings + 1] = {code = code, message = message, line = lines + 1}
    end
    local offset = masked:find("%f[%a_]goto%s+[%a_][%w_]*")
    if offset then warnAt("POSSIBLE_GOTO", "Possible goto-style control flow; inspect manually. No automatic rewrite was attempted.", offset) end
    offset = masked:find("::%s*[%a_][%w_]*%s*::")
    if offset then warnAt("POSSIBLE_LABEL", "Possible Lua-style label; Luau output may be invalid. Inspect manually.", offset) end
    if sourceText:match("^%s*$") then
        warnings[#warnings + 1] = {code = "EMPTY_OUTPUT", message = "Backend returned empty source.", line = 1}
    end
    return {warnings = warnings, syntaxValidated = false, semanticValidated = false,
        method = "heuristic tokens; comments/strings ignored; interpolations opaque"}
end
-- Metadata only: version recognition does not certify the configured backend.
function LunaUX.inspectBytecode(source)
    local data = rawBytecode(source)
    assert(type(data) == "string" and #data > 0, "Empty or invalid bytecode")
    local version = data:byte(1)
    return {bytecodeVersion = version, inputBytes = #data,
        experimentalClasses = version == 100,
        backendSupport = "backend-dependent; not probed by this method"}
end
function LunaUX.decompileDetailed(source, options)
    local started = os.clock()
    local ok, result, bytecodeVersion = pcall(function()
        local data = rawBytecode(source)
        local text = cleanSourceHeader(perform("decompile", data, options))
        return text, data:byte(1)
    end)
    if not ok then
        return {ok = false, error = tostring(result), warnings = {}, syntaxValidated = false,
            semanticValidated = false, engine = "LunaUX", backend = backend}
    end
    local diagnosis = LunaUX.diagnose(result)
    if bytecodeVersion == 100 then
        diagnosis.warnings[#diagnosis.warnings + 1] = {
            code = "EXPERIMENTAL_CLASS_BYTECODE", line = 1,
            message = "Experimental Luau class bytecode (v100). Inspect reconstructed class scope, private fields and methods; runtime equivalence is not verified.",
        }
    end
    return {ok = true, source = result, warnings = diagnosis.warnings,
        syntaxValidated = false, semanticValidated = false,
        bytecodeVersion = bytecodeVersion, experimentalClasses = bytecodeVersion == 100, elapsedSeconds = os.clock() - started,
        engine = "LunaUX", backend = backend}
end
function LunaUX.decompileBatch(sources, options)
    local limit = math.floor(math.max(1, math.min(tonumber(config.BatchLimit) or 16, 32)))
    if type(sources) ~= "table" then
        return {ok = false, error = "Expected a dense array of script Instances or raw bytecode", results = {}}
    end
    local count = 0
    for key in pairs(sources) do
        if type(key) ~= "number" or key < 1 or key % 1 ~= 0 or key > limit then
            return {ok = false, error = "Expected a dense array with at most " .. limit .. " entries", results = {}}
        end
        count = count + 1
    end
    for i = 1, count do
        if sources[i] == nil then return {ok = false, error = "Sparse arrays are not supported", results = {}} end
    end
    local results, allOk = {}, true
    for i = 1, count do
        results[i] = LunaUX.decompileDetailed(sources[i], options)
        results[i].index = i
        if not results[i].ok then allOk = false end
    end
    return {ok = allOk, count = count, results = results}
end
function LunaUX.decompile(source, options) return call("decompile", source, options) end
function LunaUX.disassemble(source) return call("disassemble", source) end
-- Returns raw graph JSON, or a comment on failure; callers should check before JSONDecode.
function LunaUX.cfg(source) return call("cfg", source) end
function LunaUX.clearCache() cache = {}; order = {} end
-- Optional global compatibility; set InstallGlobals=false to preserve existing globals.
env.LunaUX = LunaUX
env.LunaticDecompiler = LunaUX
if config.InstallGlobals ~= false then
    env.decompile = LunaUX.decompile
    env.disassemble = LunaUX.disassemble
end
return LunaUX
