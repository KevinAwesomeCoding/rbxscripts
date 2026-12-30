--!nocheck
-- template.luau -- self-gating starter for a new per-game rbxscripts script.
-- Copy to scripts/<game>/<name>.luau, set PLACE_ID / GAME_ID, fill in the TODO
-- section, then register it in Redirectory.lua (see README "Adding a new script").
--
-- Included: log helper, safe invoke with timeout, fire with cooldown, the
-- proximity-ring trick, ValueBase watcher, start/stop lifecycle, toggle button,
-- console API via getgenv().

local PLACE_ID = 0   -- TODO
local GAME_ID = 0    -- TODO
local NAME = "template"

if game.PlaceId ~= PLACE_ID and game.GameId ~= GAME_ID then
    print("[" .. NAME .. "] wrong game - not loading")
    return
end

local TAG = "[" .. NAME .. "]"
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local lp = Players.LocalPlayer

local function log(...)
    local parts = { TAG }
    for i = 1, select("#", ...) do
        parts[#parts + 1] = tostring(select(i, ...))
    end
    print(table.concat(parts, " "))
end

-- ---------- remote helpers ----------

-- InvokeServer with a watchdog; a hung remote never freezes the caller.
local function invoke(remote, timeout, ...)
    local args = table.pack(...)
    local done, result = false, nil
    task.spawn(function()
        local ok, res = pcall(function()
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end)
        result = ok and res or nil
        done = true
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < timeout do
        task.wait(0.01)
    end
    return done, result
end

local function fire(remote, cooldown, ...)
    remote:FireServer(...)
    if cooldown and cooldown > 0 then
        task.wait(cooldown)
    end
end

-- Move a proximity-check part onto the player, fire the call, put it back.
local function withRing(ring, action)
    local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
    if not ring or not hrp then return false end
    local original = ring.CFrame
    ring.CFrame = hrp.CFrame
    task.wait(0.25)
    ring.CFrame = hrp.CFrame
    local ok, err = pcall(action)
    task.wait(0.05)
    ring.CFrame = original
    if not ok then log("ring action failed:", err) end
    return ok
end

-- ---------- value helpers ----------

local function getValue(inst, default)
    if inst and inst:IsA("ValueBase") then return inst.Value end
    return default
end

local function watch(inst, callback)
    if not inst then return nil end
    callback(inst.Value)
    return inst:GetPropertyChangedSignal("Value"):Connect(function()
        callback(inst.Value)
    end)
end

-- ---------- lifecycle ----------

local enabled = false
local connections = {}

local function start()
    if enabled then return end
    enabled = true
    log("started")

    -- TODO: main loop / connections. Example:
    -- connections[#connections + 1] = RunService.Heartbeat:Connect(function()
    --     ...
    -- end)
end

local function stop()
    if not enabled then return end
    enabled = false
    for _, c in ipairs(connections) do
        pcall(function() c:Disconnect() end)
    end
    connections = {}
    log("stopped")
end

-- ---------- minimal toggle button ----------

local function makeToggle(onToggle)
    local ok, parent = pcall(gethui)
    if not ok or not parent then
        local ok2, pg = pcall(function() return lp:WaitForChild("PlayerGui", 5) end)
        parent = ok2 and pg or nil
    end
    if not parent then return nil end

    local gui = Instance.new("ScreenGui")
    gui.Name = NAME .. "_toggle"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 999
    gui.Parent = parent

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(110, 30)
    btn.Position = UDim2.new(1, -130, 1, -50)
    btn.BackgroundColor3 = Color3.fromRGB(30, 36, 48)
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.Code
    btn.TextSize = 14
    btn.TextColor3 = Color3.fromRGB(220, 230, 240)
    btn.Text = NAME .. ": OFF"
    btn.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 5)
    corner.Parent = btn

    local state = false
    btn.MouseButton1Click:Connect(function()
        state = not state
        btn.Text = NAME .. (state and ": ON" or ": OFF")
        btn.BackgroundColor3 = state and Color3.fromRGB(40, 90, 60) or Color3.fromRGB(30, 36, 48)
        onToggle(state)
    end)
    return btn
end

makeToggle(function(state)
    if state then start() else stop() end
end)

pcall(function()
    getgenv()[NAME] = {
        start = start,
        stop = stop,
        invoke = invoke,
        fire = fire,
        withRing = withRing,
        getValue = getValue,
        watch = watch,
    }
end)
