-- PreInstall of Kotlin 2.0.0 on linux/amd64 while the Kotlin/Native archive (or its .sha256) answers with a transient failure.
-- The compiler archive and its .sha256 always answer 200. Every request and the answer given is printed (LOG lines).
local test = require("vfox.test")

local sha256 = ("0123456789abcdef"):rep(4)
local state = { mode = "ok" }

local function ends_with(text, suffix)
    return text:sub(-#suffix) == suffix
end

local function answer(request)
    local url = request.url
    local short = url:match("([^/]+)$")
    if url:find("kotlin-native-", 1, true) then
        if ends_with(url, ".sha256") then
            if state.mode == "sha-reset" then
                print(("LOG %-9s %-4s %s -> connection error"):format(state.mode, request.method, short))
                return nil, "read tcp: connection reset by peer"
            end
            if state.mode == "sha-503" then
                print(("LOG %-9s %-4s %s -> 503"):format(state.mode, request.method, short))
                return { status_code = 503, body = "Service Unavailable" }
            end
            print(("LOG %-9s %-4s %s -> 200"):format(state.mode, request.method, short))
            return { status_code = 200, body = sha256 }
        end
        if state.mode == "reset" then
            print(("LOG %-9s %-4s %s -> connection error"):format(state.mode, request.method, short))
            return nil, "read tcp: connection reset by peer"
        end
        if state.mode == "503" then
            print(("LOG %-9s %-4s %s -> 503"):format(state.mode, request.method, short))
            return { status_code = 503, body = "Service Unavailable" }
        end
        print(("LOG %-9s %-4s %s -> 200"):format(state.mode, request.method, short))
        return { status_code = 200, body = "" }
    end
    if ends_with(url, ".sha256") then
        return { status_code = 200, body = sha256 }
    end
    return { status_code = 200, body = "" }
end

local plugin = test.load({ os = "linux", arch = "amd64", http = answer })

for _, name in ipairs({ "ok", "reset", "503", "sha-reset", "sha-503" }) do
    state.mode = name
    local ok, result = pcall(plugin.PreInstall, plugin, { version = "2.0.0" })
    if not ok then
        print(("MODE %-9s PreInstall raised: %s"):format(name, tostring(result)))
    else
        local native = result.addition and result.addition[1]
        print(
            ("MODE %-9s compiler sha256=%-5s native addition=%-5s native sha256=%s"):format(
                name,
                tostring(result.sha256 ~= nil),
                tostring(native ~= nil),
                tostring(native ~= nil and native.sha256 ~= nil)
            )
        )
    end
end
print("PASS: printed 5 modes")
