--!nocheck
-- 13 Days to Escape anti-AFK keepalive.
-- Client-side input/idle keepalive only: no remotes are fired, hooked, or invoked.
if game.PlaceId ~= 109877974698369 and game.GameId ~= 10769941703 then
    return
end

local Players = game:GetService("Players")
local env = type(getgenv) == "function" and getgenv() or _G

if type(env.Escape13KeepAlive) == "table" and type(env.Escape13KeepAlive.unload) == "function" then
    pcall(env.Escape13KeepAlive.unload)
end

local INTERVAL = 60
local state = {
    running = true,
    ticks = 0,
    last = 0,
    connections = {},
    idled_hooks = 0,
    idled_conn = nil,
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
            keypress(0x20)
            keyrelease(0x20)
        end)
        done = true
    end
    if not done then state.pulse_source = "none" end
end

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

task.spawn(function()
    task.wait(5)
    while state.running do
        if os.clock() - state.last >= INTERVAL then
            pulse()
        end
        task.wait(0.5)
    end
end)

local api = { state = state }
api.status = function()
    return ("active=%s ticks=%d src=%s idledHooks=%d"):format(
        tostring(state.running), state.ticks, state.pulse_source, state.idled_hooks
    )
end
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
