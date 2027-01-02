--!nocheck
-- Purgatory anti-AFK keepalive.
-- Client-side input/idle keepalive only: no remotes are fired, hooked, or invoked.
if game.PlaceId ~= 111510466699934 and game.GameId ~= 7612376466 then
    return
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local env = type(getgenv) == "function" and getgenv() or _G

-- Tear down any previous copy of this keepalive before installing a new one.
if type(env.KEEPALIVE) == "table" and type(env.KEEPALIVE.unload) == "function" then
    pcall(env.KEEPALIVE.unload)
end

local INTERVAL = 60           -- seconds between wall-clock keepalive pulses
local state = {
    running = true,
    ticks = 0,
    last = 0,
    connections = {},
    idled_hooks = 0,
    pulse_source = "none",
    vu = nil,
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

local function getVU()
    if state.vu then return state.vu end
    local ok, vu = pcall(function() return game:GetService("VirtualUser") end)
    if ok and vu then
        state.vu = vu
        return vu
    end
    return nil
end

-- One harmless "still here" pulse. VirtualUser input is indistinguishable
-- from a real player click to Roblox's idle detector; mouse/key fallbacks
-- cover executors where VirtualUser is unavailable.
local function pulse()
    if not state.running then return end
    state.ticks += 1
    state.last = os.clock()
    local done = false
    local vu = getVU()
    if vu then
        pcall(function() vu:CaptureController() end)
        pcall(function() vu:ClickButton2(Vector2.new(0, 0)) end)
        state.pulse_source = "virtualuser"
        done = true
    end
    if has("mousemoverel") then
        pcall(function() mousemoverel(1, 0) end)
        pcall(function() mousemoverel(-1, 0) end)
        done = true
    end
    if has("keypress") and has("keyrelease") then
        pcall(function()
            keypress(0x20)      -- space
            keyrelease(0x20)
        end)
        done = true
    end
    if not done then state.pulse_source = "none" end
end

-- Primary defence: neutralise the idle-disconnect trigger itself.
-- LocalPlayer may be nil at early autoexec time; poll until it exists.
local function hookIdled()
    if state.idled_conn ~= nil then return true end
    local lp = Players.LocalPlayer
    if not lp then return false end
    local ok = pcall(function()
        state.idled_conn = track(lp.Idled:Connect(function()
            state.idled_hooks += 1
            pulse()
        end))
    end)
    if ok and state.idled_conn ~= nil then
        state.idled_hooks = math.max(state.idled_hooks, 1)
    end
    return state.idled_conn ~= nil
end
hookIdled()
if state.idled_conn == nil then
    task.spawn(function()
        while state.running and state.idled_conn == nil do
            task.wait(0.5)
            hookIdled()
        end
    end)
end

-- Wall-clock timer (not Heartbeat dt) so pulses still fire if the game loop
-- stalls or the client is loading.
task.spawn(function()
    task.wait(5)
    while state.running do
        if os.clock() - state.last >= INTERVAL then
            pulse()
        end
        task.wait(0.5)
    end
end)

function state.status()
    return ("active=%s ticks=%d src=%s idledHooks=%d"):format(
        tostring(state.running), state.ticks, state.pulse_source, state.idled_hooks
    )
end

function state.pulse() pulse() end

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
    warn(("[anti-afk] keepalive active (interval %ds, idle-hook %s, src %s)")
        :format(INTERVAL, state.idled_hooks > 0 and "yes" or "no", state.pulse_source))
end
