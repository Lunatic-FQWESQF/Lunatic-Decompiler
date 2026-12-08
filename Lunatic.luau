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
    Version = "1.5.1",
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
    -- Experimental class integration disabled at user request (v1.4.2).
    -- Reject before encoding/sending, for all operation modes.
    if data:byte(1) == 100 then
        error(setmetatable({code = "CLASS_SUPPORT_DISABLED", attempts = 0, retryable = false,
            message = "Experimental Luau class bytecode v100 is disabled in this build; no request was sent."},
            {__tostring = function(e) return e.message end}), 0)
    end
    -- Reference-style output asks the engine for plain locals, not guessed renames.
    -- Copy options: never mutate the caller's table.
    if options ~= nil then
        assert(type(options) == "table", "Options must be a table")
        for key, value in pairs(options) do
            assert(type(key) == "string" and type(value) == "boolean", "Options must contain string keys and boolean values")
        end
    end
    if mode == "decompile" and (config.Style or "reference") == "reference" then
        local merged = {typeAnnotations = false, useConst = false, emitUtf = true}
        for key, value in pairs(options or {}) do merged[key] = value end
        options = merged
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
        local maxRetries = math.floor(math.max(0, math.min(tonumber(config.MaxRetries) or 2, 3)))
        local baseDelay = math.max(0.5, math.min(tonumber(config.RetryDelay) or 1, 10))
        local function fail(code, message, status, attempts, retryable)
            error(setmetatable({code = code, message = message, httpStatus = status,
                attempts = attempts, retryable = retryable}, {__tostring = function(e) return e.message end}), 0)
        end
        for attempt = 1, maxRetries + 1 do
            local waitTime = 0.5 - (os.clock() - lastRequest)
            if waitTime > 0 then task.wait(waitTime) end
            lastRequest = os.clock()
            local sent, response = pcall(requestFn, {Url = url, Method = "POST",
                Headers = {["Content-Type"] = contentType}, Body = body})
            local status = sent and type(response) == "table" and tonumber(response.StatusCode or response.Status) or 0
            status = status or 0
            local text = sent and type(response) == "table" and response.Body or ""
            if type(text) ~= "string" then text = "" end
            local transient = not sent or status == 0 or status == 408 or status == 425
                or status == 500 or status == 502 or status == 503 or status == 504
            if sent and status >= 200 and status < 300 then
                if backend == "lunatic" then
                    local decoded, parsed = pcall(function() return HttpService:JSONDecode(text) end)
                    if not decoded or type(parsed) ~= "table" then
                        fail("INVALID_RESPONSE", "Backend returned invalid JSON", status, attempt, false)
                    end
                    if not parsed.ok or type(parsed.output) ~= "string" then
                        fail("ENGINE_ERROR", tostring(parsed.error or "Invalid backend response"), status, attempt, false)
                    end
                    return parsed.output
                end
                return text
            end
            local headers = sent and type(response) == "table" and response.Headers or {}
            local retryAfter = type(headers) == "table" and tonumber(headers["Retry-After"] or headers["retry-after"]) or nil
            -- Never automatically retry rate limits or authentication failures.
            -- Do not shorten a server-requested numeric wait to force a retry.
            if transient and attempt <= maxRetries and (not retryAfter or retryAfter <= 10) then
                task.wait(math.max(baseDelay * 2 ^ (attempt - 1), retryAfter or 0))
            else
                local detail = text:gsub("[\r\n]", " "):sub(1, 300)
                if status == 0 then
                    fail("TRANSPORT_ERROR", "HTTP transport failed after " .. attempt .. " attempt(s): " .. tostring(response):sub(1, 200), nil, attempt, true)
                end
                local message = "HTTP " .. status .. " after " .. attempt .. " attempt(s): " .. detail
                if status == 500 then
                    message = message .. ". Backend failed; this may be an engine/input compatibility issue or a temporary service failure. No source was recovered."
                elseif status == 429 then
                    message = message .. ". Rate limited; wait before trying again."
                elseif status == 401 or status == 403 then
                    message = message .. ". Backend denied access; retries will not bypass this."
                end
                if retryAfter then message = message .. " Retry-After: " .. retryAfter .. " seconds." end
                fail(status == 429 and "RATE_LIMITED" or "HTTP_ERROR", message, status, attempt, transient)
            end
        end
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
local formatReferenceLayout
local layoutPasses = 0
local SAVE_HEADER = "-- Saved by UniversalSynSaveInstance (Join to Copy Games) https://discord.gg/wx4ThpAsmw"
local function cleanSourceHeader(text)
    if formatReferenceLayout and config.FormatLayout ~= false then text = formatReferenceLayout(text) end
    -- Only a recognized, contiguous leading banner block is inspected.
    -- Never touch statements, strings, function comments, copyright/license lines.
    if config.StripHeaders ~= false then
        local removed = false
        for _ = 1, 32 do
            local line, rest = text:match("^([^\n]*)\n(.*)$")
            if not line then break end
            line = line:gsub("\r$", "")
            local banner = line:match("^%-%- %[%[ lunaux%-decompiler%.dev |.* %]%]$")
            local metadata = line:match("^%-%- %[%[ Luau version %d+ | Types version %d+ | took .* %]%]$")
            local knownCredit = line == SAVE_HEADER or line:match("^%-%- Decompiled with ")
                or line:match("^%-%- Decompiled using ") or line:match("^%-%- Executor:")
            if not banner and not metadata and not knownCredit and not (removed and line:match("^%s*$")) then break end
            text = rest
            removed = true
        end
    end
    if config.IncludeSaveHeader ~= false then
        -- User-requested presentation label, not proof that a save tool ran.
        if text == SAVE_HEADER or text:sub(1, #SAVE_HEADER + 1) == SAVE_HEADER .. "\n" then return text end
        return SAVE_HEADER .. "\n\n" .. text
    end
    return text
end
function LunaUX.formatSource(text)
    assert(type(text) == "string", "formatSource expects source text")
    return cleanSourceHeader(text)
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
    local out, spans, i, n = {}, {}, 1, #text
    local function longEnd(pos)
        local equals = text:match("^%[(=*)%[", pos)
        if equals == nil then return nil end
        local close = "]" .. equals .. "]"
        local _, finish = text:find(close, pos + #equals + 2, true)
        return finish or n
    end
    local function hide(a, b)
        spans[#spans + 1] = {a, b}
        -- Preserve newline layout for meaningful line numbers.
        out[#out + 1] = text:sub(a, b):gsub("[^\r\n]", " ")
    end
    local scanQuoted, scanExpression
    scanQuoted = function(pos, quote)
        local at = pos + 1
        while at <= n do
            local c = text:sub(at, at)
            if c == "\\" then at = at + 2
            elseif c == quote then return at
            elseif quote == "`" and c == "{" then at = scanExpression(at + 1)
            else at = at + 1 end
        end
        return n
    end
    scanExpression = function(pos)
        local depth, at = 1, pos
        while at <= n do
            local c = text:sub(at, at)
            if c == '"' or c == "'" or c == "`" then at = scanQuoted(at, c) + 1
            elseif text:sub(at, at + 1) == "--" then
                local finish = longEnd(at + 2)
                at = finish and (finish + 1) or (text:find("\n", at + 2, true) or (n + 1))
            elseif c == "[" and longEnd(at) then at = longEnd(at) + 1
            elseif c == "{" then depth = depth + 1; at = at + 1
            elseif c == "}" then
                depth = depth - 1
                if depth == 0 then return at + 1 end
                at = at + 1
            else at = at + 1 end
        end
        return n + 1
    end
    while i <= n do
        local c = text:sub(i, i)
        if text:sub(i, i + 1) == "--" then
            local finish = longEnd(i + 2)
            if not finish then finish = (text:find("\n", i + 2, true) or (n + 1)) - 1 end
            hide(i, finish)
            i = finish + 1
        elseif c == '"' or c == "'" or c == "`" then
            local finish = scanQuoted(i, c)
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
    return table.concat(out), spans
end
-- Whitespace-only reference layout. Existing block indentation is respected;
-- no parser-free guess is made about scope, operators, expressions or names.
formatReferenceLayout = function(text)
    layoutPasses = layoutPasses + 1
    local masked, spans = maskNonCode(text)
    local out, position, spanIndex, lastBlank = {}, 1, 1, false
    local previousCode, previousWidth = "", -1
    while position <= #text do
        local newline = text:find("\n", position, true)
        local finish = newline and (newline - 1) or #text
        local line = text:sub(position, finish)
        local maskLine = masked:sub(position, finish)
        while spans[spanIndex] and spans[spanIndex][2] < position do spanIndex = spanIndex + 1 end
        -- Protect entire lines that start within a multiline literal/comment,
        -- including blank lines inside it. Their bytes and line endings stay exact.
        local inside = spans[spanIndex] and spans[spanIndex][1] < position and spans[spanIndex][2] >= position
        if inside then
            out[#out + 1] = line .. (newline and "\n" or "")
            lastBlank = false
            previousCode = ""
        else
            local code = maskLine:match("^%s*(.-)%s*$") or ""
            local blank = line:match("^%s*$") ~= nil
            if not blank or not lastBlank then
                local leading = line:match("^[ \t]*") or ""
                local width = 0
                for ch in leading:gmatch(".") do
                    if ch == "\t" then width = width + (4 - width % 4) else width = width + 1 end
                end
                local indent = string.rep("\t", math.floor(width / 4)) .. string.rep(" ", width % 4)
                -- Convert only a real trailing generated line-info comment,
                -- verified against lexical spans (never text inside a literal).
                local commentAt, lineNumber, extra = line:match("()%-%-%[%[%s*Line:%s*(%d+)(.-)%]%]%s*\r?$")
                if commentAt then
                    local absolute = position + commentAt - 1
                    local isComment = false
                    for j = spanIndex, #spans do
                        if spans[j][1] > absolute then break end
                        if spans[j][1] == absolute then isComment = true; break end
                    end
                    if isComment then
                        line = line:sub(1, commentAt - 1) .. "-- line: " .. lineNumber .. extra:gsub("%s+$", "") .. (line:sub(-1) == "\r" and "\r" or "")
                    end
                end
                local namedFunction = code:match("^local%s+function%s+") or code:match("^function%s+[%a_]")
                local currentLocal = code:match("^local%s+") ~= nil
                local previousLocal = previousCode:match("^local%s+") ~= nil
                local currentControl = code:match("^if%s+") or code:match("^for%s+") or code:match("^while%s+") or code == "repeat"
                local closing = code:match("^end%f[^%w_]") or code == "end" or code:match("^else") or code:match("^until%s+")
                local previousEnd = previousCode:match("^end[%s%p]*$") ~= nil
                local previousOpen = previousCode:match("then%s*$") or previousCode:match("do%s*$") or previousCode == "else" or previousCode == "repeat" or previousCode:match("{%s*$")
                local boundary = namedFunction or (previousEnd and not closing and code ~= "")
                if width == previousWidth and not previousOpen and not closing and code ~= "" then
                    boundary = boundary or currentControl or code:match("^return%f[^%w_]") or code == "return"
                        or (currentLocal ~= previousLocal)
                end
                if boundary and #out > 0 and not lastBlank and previousCode ~= "" then out[#out + 1] = "\n" end
                if blank then
                    out[#out + 1] = newline and "\n" or ""
                else
                    -- Leading whitespace is outside the protected token; don't
                    -- change the rest of a line (including literal/comment bytes).
                    out[#out + 1] = indent .. line:sub(#leading + 1) .. (newline and "\n" or "")
                end
                lastBlank = blank
                if code ~= "" then previousCode = code; previousWidth = width end
            end
        end
        if not newline then break end
        position = newline + 1
    end
    return table.concat(out)
end
function LunaUX.formatLayout(text)
    assert(type(text) == "string", "formatLayout expects source text")
    return formatReferenceLayout(text)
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
        local failure = type(result) == "table" and result or {}
        return {ok = false, error = tostring(result), errorCode = failure.code or "CLIENT_ERROR",
            httpStatus = failure.httpStatus, attempts = failure.attempts,
            retryable = failure.retryable or false, warnings = {}, syntaxValidated = false,
            semanticValidated = false, engine = "LunaUX", backend = backend}
    end
    local diagnosis = LunaUX.diagnose(result)
    return {ok = true, source = result, warnings = diagnosis.warnings,
        syntaxValidated = false, semanticValidated = false,
        bytecodeVersion = bytecodeVersion, elapsedSeconds = os.clock() - started,
        engine = "LunaUX", backend = backend}
end
-- Explicit alternative request to the SAME configured backend. May still fail.
function LunaUX.decompileConservative(source)
    return LunaUX.decompileDetailed(source, {
        typeAnnotations = false, useConst = false, stringInterpolation = false,
        transformCompoundAssignments = false, virtualizeContinues = false,
        collapseGuardClasuses = false, inlineEmptyFunctions = false,
        inlineTroughBlock = false, emitUtf = true,
    })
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
function LunaUX.getIntegrationStatus()
    return {version = LunaUX.Version, layoutEnabled = config.FormatLayout ~= false,
        layoutPasses = layoutPasses, globalDecompileIsLunatic = env.decompile == LunaUX.decompile,
        globalDisassembleIsLunatic = env.disassemble == LunaUX.disassemble}
end
function LunaUX.installGlobals()
    env.decompile = LunaUX.decompile
    env.disassemble = LunaUX.disassemble
    return LunaUX.getIntegrationStatus()
end
-- Optional global compatibility; set InstallGlobals=false to preserve existing globals.
env.LunaUX = LunaUX
env.LunaticDecompiler = LunaUX
if config.InstallGlobals ~= false then
    env.decompile = LunaUX.decompile
    env.disassemble = LunaUX.disassemble
end
return LunaUX
