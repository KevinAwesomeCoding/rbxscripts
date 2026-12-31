--!nocheck
-- Purgatory anti-AFK keepalive.
-- Client-side input/idle keepalive only: no remotes are fired, hooked, or invoked.
if game.PlaceId ~= 111510466699934 and game.GameId ~= 7612376466 then
    return
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local localPlayer = Players.LocalPlayer
local env = type(getgenv) == "function" and getgenv() or _G

-- Tear down any previous copy of this keepalive before installing a new one.
if type(env.KEEPALIVE) == "table" and type(env.KEEPALIVE.unload) == "function" then
    pcall(env.KEEPALIVE.unload)
end

local INTERVAL = 120          -- seconds between keepalive pulses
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

-- One harmless "still here" pulse: nudge the mouse a pixel and tap a neutral key.
local function pulse()
    if not state.running then return end
    state.ticks = state.ticks + 1
    state.last = os.clock()

    if has("mousemoverel") then
        pcall(function() mousemoverel(1, 0) end)
        pcall(function() mousemoverel(-1, 0) end)
    end
    if has("keypress") and has("keyrelease") then
        pcall(function()
            keypress(0x20)      -- space
            keyrelease(0x20)
        end)
    end
end

-- Primary defence: neutralise the idle-disconnect trigger itself.
if localPlayer then
    local idled = localPlayer:FindFirstChildOfClass("PlayerScripts")
    local ok = pcall(function()
        local conn = localPlayer.Idled:Connect(function()
            state.idled_hooks = state.idled_hooks + 1
            pulse()
        end)
        track(conn)
    end)
    if ok then
        state.idled_hooks = math.max(state.idled_hooks, 1)
    end
end

-- Fallback defence: periodic pulse so long AFK stretches never look idle.
local acc = 0
track(RunService.Heartbeat:Connect(function(dt)
    if not state.running then return end
    acc = acc + dt
    if acc >= INTERVAL then
        acc = 0
        pulse()
    end
end))

function state.unload()
    state.running = false
    for _, conn in ipairs(state.connections) do
        pcall(function() conn:Disconnect() end)
    end
    state.connections = {}
    if env.KEEPALIVE == state then
        env.KEEPALIVE = nil
    end
end

env.KEEPALIVE = state

if type(warn) == "function" then
    warn(("[anti-afk] keepalive active (interval %ds, idle-hook %s)")
        :format(INTERVAL, state.idled_hooks > 0 and "yes" or "no"))
end
