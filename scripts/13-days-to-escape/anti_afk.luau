--!nocheck
-- 13 Days to Escape anti-AFK keepalive.
-- Client-side input/idle keepalive only: no remotes are fired, hooked, or invoked.
if game.PlaceId ~= 109877974698369 and game.GameId ~= 10769941703 then
    return
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local localPlayer = Players.LocalPlayer
local env = type(getgenv) == "function" and getgenv() or _G

if type(env.Escape13KeepAlive) == "table" and type(env.Escape13KeepAlive.unload) == "function" then
    pcall(env.Escape13KeepAlive.unload)
end

local INTERVAL = 120
local state = {
    running = true,
    ticks = 0,
    last = 0,
    connections = {},
    idled_hooks = 0,
}

local function track(conn)
    if conn then
        table.insert(state.connections, conn)
    end
    return conn
end

local function has(name)
    return type(env[name]) == "function"
end

local function pulse()
    if not state.running then return end
    state.ticks += 1
    state.last = os.clock()
    if has("mousemoverel") then
        pcall(function() mousemoverel(1, 0) end)
        pcall(function() mousemoverel(-1, 0) end)
    end
    if has("keypress") and has("keyrelease") then
        pcall(function()
            keypress(0x20)
            keyrelease(0x20)
        end)
    end
end

if localPlayer then
    local ok = pcall(function()
        local conn = localPlayer.Idled:Connect(function()
            state.idled_hooks += 1
            pulse()
        end)
        track(conn)
    end)
    if ok then
        state.idled_hooks = math.max(state.idled_hooks, 1)
    end
end

local acc = 0
track(RunService.Heartbeat:Connect(function(dt)
    if not state.running then return end
    acc += dt
    if acc >= INTERVAL then
        acc = 0
        pulse()
    end
end))

local api = { state = state }
function api.pulse() pulse() end
function api.unload()
    if not state.running then return end
    state.running = false
    for _, conn in ipairs(state.connections) do pcall(function() conn:Disconnect() end) end
    state.connections = {}
    if env.Escape13KeepAlive == api then env.Escape13KeepAlive = nil end
end
env.Escape13KeepAlive = api
print("[Escape13] anti-AFK active")
